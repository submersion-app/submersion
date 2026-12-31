#include "dive_computer_host_api_impl.h"

#include <limits.h>
#include <stdlib.h>
#include <string.h>

extern "C" {
#include "ble_io_stream.h"
#include "ble_scanner.h"
#include "dive_converter.h"
#include "libdc_wrapper.h"
#include "serial_io_stream.h"
#include "serial_scanner.h"
#include "usbhid_enumerator.h"
#include "usbhid_io_stream.h"
}

// Context passed as user_data through the VTable.
struct HostApiContext {
  FlBinaryMessenger* messenger;
  LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
  BleScanner* ble_scanner;
  SerialScanner* serial_scanner;
  // The current download's session and BLE stream, published so Cancel and
  // the PIN prompt on the main thread can reach them. Each download thread
  // owns and frees its own; it withdraws them from here only while they are
  // still current, so a retry started after a cancel is never touched by the
  // download it replaced. Both are guarded by download_mutex.
  GMutex download_mutex;
  BleIoStream* ble_stream;
  libdc_download_session_t* session;
  // The newest download thread. The next download joins it before
  // connecting, so download attempts run one after another.
  GThread* download_thread;
  // Owners: the method-handler registration and each download thread. The
  // context is freed when the last of them lets go, so a download still
  // running at teardown never touches freed memory.
  gint ref_count;
  // When true, on_dive_downloaded buffers dives instead of dispatching them
  // immediately. Used during multi-port probing to avoid leaking phantom
  // dives from a wrong port to Flutter.
  gboolean buffer_dives;
  GList* buffered_dives;  // list of LibdivecomputerPluginParsedDive*
};

static HostApiContext* host_api_context_ref(HostApiContext* ctx) {
  g_atomic_int_inc(&ctx->ref_count);
  return ctx;
}

// Free the context once nothing holds it. The session and streams are not
// here: they belong to the download thread that opened them.
static void host_api_context_destroy(HostApiContext* ctx) {
  // The log callback holds this context as its userdata. Nothing logs by
  // now (no download thread holds a reference), so clearing it here is safe.
  libdc_set_log_callback(nullptr, nullptr);
  if (ctx->download_thread != nullptr) g_thread_unref(ctx->download_thread);
  g_mutex_clear(&ctx->download_mutex);
  if (ctx->buffered_dives != nullptr) {
    g_list_free_full(ctx->buffered_dives, g_object_unref);
  }
  if (ctx->flutter_api != nullptr) {
    g_object_unref(ctx->flutter_api);
  }
  delete ctx;
}

static gboolean host_api_context_destroy_idle(gpointer data) {
  host_api_context_destroy(static_cast<HostApiContext*>(data));
  return G_SOURCE_REMOVE;
}

static void host_api_context_unref(HostApiContext* ctx) {
  if (!g_atomic_int_dec_and_test(&ctx->ref_count)) return;
  // The Flutter objects belong to the main thread, so a download thread that
  // lets go last hands the free over to it.
  if (g_main_context_is_owner(g_main_context_default())) {
    host_api_context_destroy(ctx);
  } else {
    g_idle_add(host_api_context_destroy_idle, ctx);
  }
}

// The method handlers are being cleared. A download still running keeps its
// own reference; stop it, and wake a PIN prompt it may be blocked on (an
// empty PIN reads as cancelled), so it ends and lets go promptly.
static void host_api_context_free(gpointer data) {
  auto* ctx = static_cast<HostApiContext*>(data);
  if (ctx->ble_scanner != nullptr) {
    ble_scanner_free(ctx->ble_scanner);
    ctx->ble_scanner = nullptr;
  }
  if (ctx->serial_scanner != nullptr) {
    serial_scanner_free(ctx->serial_scanner);
    ctx->serial_scanner = nullptr;
  }
  g_mutex_lock(&ctx->download_mutex);
  if (ctx->session != nullptr) libdc_download_cancel(ctx->session);
  if (ctx->ble_stream != nullptr) ble_io_stream_submit_pin(ctx->ble_stream, "");
  g_mutex_unlock(&ctx->download_mutex);
  host_api_context_unref(ctx);
}

// A reference to the Flutter API for a callback queued to the main thread,
// which may run after the context has been freed. The callback unrefs it.
static LibdivecomputerPluginDiveComputerFlutterApi* flutter_api_ref(
    HostApiContext* ctx) {
  return static_cast<LibdivecomputerPluginDiveComputerFlutterApi*>(
      g_object_ref(ctx->flutter_api));
}

// Converts a libdivecomputer transport bitmask to a Pigeon-compatible FlValue
// list of TransportType enum values.
static FlValue* transports_to_fl_value(unsigned int transports) {
  FlValue* list = fl_value_new_list();
  if (transports & LIBDC_TRANSPORT_BLE) {
    fl_value_append_take(
        list,
        fl_value_new_custom(
            129, fl_value_new_int(LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_BLE),
            (GDestroyNotify)fl_value_unref));
  }
  // USB HID is reported as USB, which is the cable the user is holding; the
  // app has no separate HID transfer mode and does not want one.
  //
  // It was suppressed until issue #1271, because advertising a transport with
  // nothing behind it sent HID-only devices (the Suunto EON Steel family) into
  // the serial path's "No USB serial ports found" dead end (#143).
  // usbhid_io_stream.c is that missing transport, so the bit can be told the
  // truth again.
  if (transports & (LIBDC_TRANSPORT_USB | LIBDC_TRANSPORT_USBHID)) {
    fl_value_append_take(
        list,
        fl_value_new_custom(
            129, fl_value_new_int(LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_USB),
            (GDestroyNotify)fl_value_unref));
  }
  if (transports & LIBDC_TRANSPORT_SERIAL) {
    fl_value_append_take(
        list,
        fl_value_new_custom(
            129,
            fl_value_new_int(LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_SERIAL),
            (GDestroyNotify)fl_value_unref));
  }
  if (transports & LIBDC_TRANSPORT_IRDA) {
    fl_value_append_take(
        list,
        fl_value_new_custom(
            129,
            fl_value_new_int(LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_INFRARED),
            (GDestroyNotify)fl_value_unref));
  }
  return list;
}

// --- BLE scanner callbacks ---

static void on_ble_device_discovered(
    LibdivecomputerPluginDiscoveredDevice* device, gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);
  libdivecomputer_plugin_dive_computer_flutter_api_on_device_discovered(
      ctx->flutter_api, device, nullptr, nullptr, nullptr);
}

static void on_ble_scan_complete(gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);
  libdivecomputer_plugin_dive_computer_flutter_api_on_discovery_complete(
      ctx->flutter_api, nullptr, nullptr, nullptr);
}

// Stops and frees the BLE scanner, if any, without reporting completion:
// Dart marks a scan it stopped as finished itself, and a report from one
// arrives after the next scan began, where it reads as that scan ending.
// Stopped before it is freed, or BlueZ keeps discovering for this client
// and refuses the next StartDiscovery with InProgress.
static void stop_ble_scanner(HostApiContext* ctx) {
  if (ctx->ble_scanner == nullptr) return;
  ctx->ble_scanner->on_complete = nullptr;
  ble_scanner_stop(ctx->ble_scanner);
  ble_scanner_free(ctx->ble_scanner);
  ctx->ble_scanner = nullptr;
}

// --- Serial scanner callbacks ---

static void on_serial_device_discovered(
    LibdivecomputerPluginDiscoveredDevice* device, gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);
  libdivecomputer_plugin_dive_computer_flutter_api_on_device_discovered(
      ctx->flutter_api, device, nullptr, nullptr, nullptr);
}

static void on_serial_scan_complete(gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);
  libdivecomputer_plugin_dive_computer_flutter_api_on_discovery_complete(
      ctx->flutter_api, nullptr, nullptr, nullptr);
}

// --- Download thread data ---

struct DownloadThreadData {
  HostApiContext* ctx;
  gchar* vendor;
  gchar* product;
  guint32 model;
  gchar* address;
  gchar* fingerprint;
  LibdivecomputerPluginTransportType transport;
  // Set the device clock after a successful download (issue #1216).
  gboolean sync_clock;
  // This download's session, created before the thread starts so a cancel
  // can never arrive before it exists. Freed by download_thread_func.
  libdc_download_session_t* session;
  // The download this one replaced, joined before connecting so its
  // teardown (Disconnect included) cannot reach this download's link.
  GThread* previous_thread;
};

// Whether a plugged-in HID device belongs to the model this download selected.
//
// Which HID device belongs to which dive computer is libdivecomputer's
// knowledge, held in the vendor and product id tables inside dc_filter_uwatec
// and dc_filter_suunto, so the question goes to libdc_usbhid_match rather than
// to a table kept here (issue #1271).
static gboolean usbhid_matches_selected_model(unsigned short vendor_id,
                                              unsigned short product_id,
                                              gpointer user_data) {
  auto* td = static_cast<DownloadThreadData*>(user_data);
  return libdc_usbhid_match(td->vendor, td->product, td->model, vendor_id,
                            product_id) != 0;
}

static void download_thread_data_free(DownloadThreadData* data) {
  g_free(data->vendor);
  g_free(data->product);
  g_free(data->address);
  g_free(data->fingerprint);
  host_api_context_unref(data->ctx);
  delete data;
}

// Forward a libdivecomputer log line to Dart's debug log (issue #5820).
// Linux had no native log route, so not even libdivecomputer's errors reached
// a diver's exported log. Only libdc_log_level_exported lines are sent:
// errors, warnings and the wrapper's once-per-download summary lines, never
// the per-packet INFO dumps, each of which would be a main-loop task.
struct LogCallbackData {
  LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
  gchar* level;
  gchar* message;
};

static gboolean log_callback_idle(gpointer data) {
  auto* cbd = static_cast<LogCallbackData*>(data);
  libdivecomputer_plugin_dive_computer_flutter_api_on_log_event(
      cbd->flutter_api, "LDC", cbd->level, cbd->message, nullptr, nullptr,
      nullptr);
  g_object_unref(cbd->flutter_api);
  g_free(cbd->level);
  g_free(cbd->message);
  delete cbd;
  return G_SOURCE_REMOVE;
}

// The libdc_set_log_callback target, with the context as userdata. Runs on
// whichever thread logs, mostly the download thread.
static void forward_libdc_log(int level, const char* message, void* userdata) {
  auto* ctx = static_cast<HostApiContext*>(userdata);
  if (ctx == nullptr || message == nullptr ||
      !libdc_log_level_exported(level)) {
    return;
  }
  auto* cbd = new LogCallbackData();
  cbd->flutter_api = flutter_api_ref(ctx);
  cbd->level = g_strdup(libdc_log_level_name(level));
  cbd->message = g_strdup(message);
  g_idle_add(log_callback_idle, cbd);
}

// Dispatch download progress to the main thread via g_idle_add.
// Flutter API calls must not be made from the download thread.
struct ProgressCallbackData {
    LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
    int64_t current;
    int64_t maximum;
};

static gboolean progress_callback_idle(gpointer data) {
    auto* cbd = static_cast<ProgressCallbackData*>(data);
    LibdivecomputerPluginDownloadProgress* progress =
        libdivecomputer_plugin_download_progress_new(
            cbd->current, cbd->maximum, "downloading");
    libdivecomputer_plugin_dive_computer_flutter_api_on_download_progress(
        cbd->flutter_api, progress, nullptr, nullptr, nullptr);
    g_object_unref(progress);
    g_object_unref(cbd->flutter_api);
    delete cbd;
    return G_SOURCE_REMOVE;
}

static void on_download_progress(unsigned int current, unsigned int maximum,
                                 void* userdata) {
  auto* ctx = static_cast<HostApiContext*>(userdata);
  auto* cbd = new ProgressCallbackData();
  cbd->flutter_api = flutter_api_ref(ctx);
  cbd->current = (int64_t)current;
  cbd->maximum = (int64_t)maximum;
  g_idle_add(progress_callback_idle, cbd);
}

// Dispatch downloaded dive to the main thread via g_idle_add.
struct DiveCallbackData {
    LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
    LibdivecomputerPluginParsedDive* parsed;
};

static gboolean dive_callback_idle(gpointer data) {
    auto* cbd = static_cast<DiveCallbackData*>(data);
    libdivecomputer_plugin_dive_computer_flutter_api_on_dive_downloaded(
        cbd->flutter_api, cbd->parsed, nullptr, nullptr, nullptr);
    g_object_unref(cbd->parsed);
    g_object_unref(cbd->flutter_api);
    delete cbd;
    return G_SOURCE_REMOVE;
}

static void on_dive_downloaded(const libdc_parsed_dive_t* dive,
                               void* userdata) {
  auto* ctx = static_cast<HostApiContext*>(userdata);
  LibdivecomputerPluginParsedDive* parsed = convert_parsed_dive(dive);
  if (parsed != nullptr) {
    if (ctx->buffer_dives) {
      // During multi-port probing, buffer dives until we confirm the port
      // is correct. This prevents phantom dives from wrong ports leaking
      // to Flutter.
      ctx->buffered_dives = g_list_append(ctx->buffered_dives, parsed);
    } else {
      auto* cbd = new DiveCallbackData();
      cbd->flutter_api = flutter_api_ref(ctx);
      cbd->parsed = parsed;
      g_idle_add(dive_callback_idle, cbd);
    }
  }
}

// Flush buffered dives to Flutter via g_idle_add. Called after a successful
// download during multi-port probing.
static void flush_buffered_dives(HostApiContext* ctx) {
    for (GList* l = ctx->buffered_dives; l != NULL; l = l->next) {
        auto* parsed = static_cast<LibdivecomputerPluginParsedDive*>(l->data);
        auto* cbd = new DiveCallbackData();
        cbd->flutter_api = flutter_api_ref(ctx);
        cbd->parsed = parsed;
        g_object_ref(parsed);
        g_idle_add(dive_callback_idle, cbd);
    }
    g_list_free_full(ctx->buffered_dives, g_object_unref);
    ctx->buffered_dives = nullptr;
}

// Discard buffered dives from a failed probe attempt.
static void clear_buffered_dives(HostApiContext* ctx) {
    if (ctx->buffered_dives != nullptr) {
        g_list_free_full(ctx->buffered_dives, g_object_unref);
        ctx->buffered_dives = nullptr;
    }
}

struct PinCallbackData {
    LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
    gchar* address;
};

static gboolean pin_callback_idle(gpointer data) {
    auto* cbd = static_cast<PinCallbackData*>(data);
    libdivecomputer_plugin_dive_computer_flutter_api_on_pin_code_required(
        cbd->flutter_api, cbd->address, nullptr, nullptr, nullptr);
    g_free(cbd->address);
    g_object_unref(cbd->flutter_api);
    delete cbd;
    return G_SOURCE_REMOVE;
}

static void on_pin_code_required(const gchar* address, gpointer user_data) {
    auto* ctx = static_cast<HostApiContext*>(user_data);
    auto* cbd = new PinCallbackData();
    cbd->flutter_api = flutter_api_ref(ctx);
    cbd->address = g_strdup(address);
    g_idle_add(pin_callback_idle, cbd);
}

// Helper to send error events from the download thread to the main thread.
struct ErrorCallbackData {
    LibdivecomputerPluginDiveComputerFlutterApi* flutter_api;
    gchar* code;
    gchar* message;
};

static gboolean error_callback_idle(gpointer data) {
    auto* cbd = static_cast<ErrorCallbackData*>(data);
    LibdivecomputerPluginDiveComputerError* error =
        libdivecomputer_plugin_dive_computer_error_new(cbd->code, cbd->message);
    libdivecomputer_plugin_dive_computer_flutter_api_on_error(
        cbd->flutter_api, error, nullptr, nullptr, nullptr);
    g_object_unref(error);
    g_free(cbd->code);
    g_free(cbd->message);
    g_object_unref(cbd->flutter_api);
    delete cbd;
    return G_SOURCE_REMOVE;
}

static void send_error_from_thread(HostApiContext* ctx,
                                   const gchar* code,
                                   const gchar* message) {
    auto* cbd = new ErrorCallbackData();
    cbd->flutter_api = flutter_api_ref(ctx);
    cbd->code = g_strdup(code);
    cbd->message = g_strdup(message);
    g_idle_add(error_callback_idle, cbd);
}

// Cancel check for the BLE connect wait: reads the cancelled flag that
// handle_cancel_download sets, before libdc_download_run is reached.
static gboolean ble_download_cancelled(gpointer user_data) {
  return libdc_download_is_cancelled(
             static_cast<const libdc_download_session_t*>(user_data)) != 0;
}

// Publish |stream| as the current download's, for the PIN prompt.
static void publish_ble_stream(HostApiContext* ctx, BleIoStream* stream) {
  g_mutex_lock(&ctx->download_mutex);
  ctx->ble_stream = stream;
  g_mutex_unlock(&ctx->download_mutex);
}

// Withdraw |stream| unless a newer download has replaced it, then free it.
static void release_ble_stream(HostApiContext* ctx, BleIoStream* stream) {
  g_mutex_lock(&ctx->download_mutex);
  if (ctx->ble_stream == stream) ctx->ble_stream = nullptr;
  g_mutex_unlock(&ctx->download_mutex);
  ble_io_stream_free(stream);
}

// One download. Every stream it opens is its own and is closed here;
// |session| belongs to download_thread_func, which frees it afterwards.
static void run_download(HostApiContext* ctx, DownloadThreadData* td,
                         libdc_download_session_t* session) {
  BleIoStream* ble_stream = nullptr;

  // Only the BLE and serial/USB paths below have a byte pipe, and the routing
  // further down treats everything that is not BLE as serial, so an infrared
  // device would probe serial ports. Reject it as Android and Darwin do
  // (issue #2841).
  if (td->transport == LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_INFRARED) {
    send_error_from_thread(ctx, "unsupported_transport",
                           "Infrared transport is not supported on Linux");
    return;
  }

  // Set up download callbacks.
  libdc_download_callbacks_t dl_callbacks = {0};
  dl_callbacks.on_progress = on_download_progress;
  dl_callbacks.on_dive = on_dive_downloaded;
  dl_callbacks.userdata = ctx;

  unsigned int serial_number = 0;
  unsigned int firmware_version = 0;
  libdc_clock_sync_status_t clock_sync = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
  char error_buf[256] = {0};

  // Decode fingerprint from hex string.
  unsigned char* fp_data = NULL;
  unsigned int fp_size = 0;
  if (td->fingerprint != NULL && td->fingerprint[0] != '\0') {
      size_t hex_len = strlen(td->fingerprint);
      fp_size = (unsigned int)(hex_len / 2);
      fp_data = (unsigned char*)g_malloc(fp_size);
      for (unsigned int i = 0; i < fp_size; i++) {
          char byte_str[3] = { td->fingerprint[i*2], td->fingerprint[i*2+1], '\0' };
          fp_data[i] = (unsigned char)strtol(byte_str, NULL, 16);
      }
  }

  // Set up I/O based on transport type.
  libdc_io_callbacks_t io_callbacks = {0};
  unsigned int transport_flag = 0;
  int rc = -1;

  if (td->transport == LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_BLE) {
    transport_flag = LIBDC_TRANSPORT_BLE;

    // Convert BLE address (AA:BB:CC:DD:EE:FF) to D-Bus object path
    // (/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF).
    g_autofree gchar* addr_underscored = g_strdup(td->address);
    for (gchar* p = addr_underscored; *p; p++) {
      if (*p == ':') *p = '_';
    }
    g_autofree gchar* device_path =
        g_strdup_printf("/org/bluez/hci0/dev_%s", addr_underscored);

    ble_stream = ble_io_stream_new();
    ble_io_stream_set_device_address(ble_stream, td->address);
    ble_io_stream_set_pin_callback(ble_stream, on_pin_code_required, ctx);
    ble_io_stream_set_cancel_check(ble_stream, ble_download_cancelled, session);
    publish_ble_stream(ctx, ble_stream);
    if (!ble_io_stream_connect(ble_stream, device_path)) {
      // A cancelled connect is not reported: the app has already left this
      // download, and a retry's listener must not receive its error.
      if (!libdc_download_is_cancelled(session)) {
        // Name the step that broke, so a report says more than "failed".
        const gchar* reason = ble_io_stream_connect_failure(ble_stream);
        g_autofree gchar* message =
            reason != nullptr
                ? g_strdup_printf("Failed to connect to BLE device: %s", reason)
                : g_strdup("Failed to connect to BLE device");
        send_error_from_thread(ctx, "connect_failed", message);
      }
      release_ble_stream(ctx, ble_stream);
      g_free(fp_data);
      return;
    }
    io_callbacks = ble_io_stream_make_callbacks(ble_stream);

    rc = libdc_download_run(
        session,
        td->vendor, td->product, td->model,
        transport_flag,
        &io_callbacks,
        fp_data, fp_size,
        td->sync_clock ? 1 : 0,
        &dl_callbacks,
        &serial_number, &firmware_version, &clock_sync,
        error_buf, sizeof(error_buf));
  } else {
    // Serial or USB transport.
    transport_flag = LIBDC_TRANSPORT_SERIAL;

    // Build list of candidate ports. If the address is a device path, use it
    // directly. Otherwise (manual model selection), enumerate available ports.
    // We attempt a full download per port because many serial devices are
    // openable but are not the target dive computer.
    gboolean found = FALSE;
    gchar* probe_msg = NULL;

    // USB HID computers first. A HID-only model (the Scubapro G2 family, the
    // Suunto EON Steel family) has no serial port to find, and probing
    // unrelated ports before it would write dive-computer handshake bytes at
    // hardware that is not the target (issue #1271).
    const unsigned int descriptor_transports =
        libdc_descriptor_transports(td->vendor, td->product, td->model);
    const gboolean hid_capable =
        (descriptor_transports & LIBDC_TRANSPORT_USBHID) != 0;
    gboolean hid_succeeded = FALSE;
    g_autoptr(GString) hid_probe_log = g_string_new(NULL);

    if (hid_capable) {
      g_autoptr(GPtrArray) hid_devices =
          usb_hid_enumerate_matching(usbhid_matches_selected_model, td);
      // Buffer dives so a device that answers but is not the target cannot
      // dispatch phantom dives to Flutter, exactly as the serial probe does.
      ctx->buffer_dives = TRUE;
      for (guint i = 0; i < hid_devices->len; i++) {
        UsbHidDevice* hid =
            static_cast<UsbHidDevice*>(g_ptr_array_index(hid_devices, i));
        g_autofree gchar* label = usb_hid_device_display_name(hid);
        clear_buffered_dives(ctx);

        UsbHidIoStream* usbhid_stream = usbhid_io_stream_new();
        g_autofree gchar* reason =
            usbhid_io_stream_open(usbhid_stream, hid);
        if (reason != NULL) {
          g_string_append_printf(hid_probe_log, "  %s: %s\n", label, reason);
          usbhid_io_stream_free(usbhid_stream);
          continue;
        }

        io_callbacks = usbhid_io_stream_make_callbacks(usbhid_stream);
        serial_number = 0;
        firmware_version = 0;
        clock_sync = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
        memset(error_buf, 0, sizeof(error_buf));

        rc = libdc_download_run(
            session,
            td->vendor, td->product, td->model,
            LIBDC_TRANSPORT_USBHID,
            &io_callbacks,
            fp_data, fp_size,
            td->sync_clock ? 1 : 0,
            &dl_callbacks,
            &serial_number, &firmware_version, &clock_sync,
            error_buf, sizeof(error_buf));

        usbhid_io_stream_free(usbhid_stream);

        if (rc == 0 || rc == LIBDC_STATUS_CANCELLED) {
          hid_succeeded = TRUE;
          break;
        }
        g_string_append_printf(hid_probe_log, "  %s: download failed (rc=%d)\n",
                               label, rc);
      }

      if (hid_succeeded) {
        flush_buffered_dives(ctx);
      } else {
        clear_buffered_dives(ctx);
      }
      ctx->buffer_dives = FALSE;
    }

    if (hid_succeeded) {
      found = TRUE;
    } else if (hid_capable && !(descriptor_transports &
                                (LIBDC_TRANSPORT_SERIAL | LIBDC_TRANSPORT_USB))) {
      // HID-only hardware. There is no serial port to fall back to, so the
      // serial wording would send the user hunting for the wrong thing.
      if (hid_probe_log->len > 0) {
        probe_msg = g_strdup_printf("No dive computer found. Tried:\n%s",
                                    hid_probe_log->str);
      } else {
        probe_msg = g_strdup_printf(
            "No %s found over USB. Is it connected to this computer and "
            "powered on?",
            td->product);
      }
    } else if (g_str_has_prefix(td->address, "/dev/")) {
      SerialIoStream* serial_stream = serial_io_stream_new();
      if (serial_io_stream_open(serial_stream, td->address)) {
        io_callbacks = serial_io_stream_make_callbacks(serial_stream);
        rc = libdc_download_run(
            session,
            td->vendor, td->product, td->model,
            transport_flag,
            &io_callbacks,
            fp_data, fp_size,
            td->sync_clock ? 1 : 0,
            &dl_callbacks,
            &serial_number, &firmware_version, &clock_sync,
            error_buf, sizeof(error_buf));
        found = TRUE;
      } else {
        probe_msg = g_strdup_printf(
            "Failed to open serial port %s", td->address);
      }
      serial_io_stream_free(serial_stream);
    } else {
      g_auto(GStrv) ports = serial_enumerate_ports();
      g_autoptr(GString) probe_log = g_string_new(NULL);
      int port_count = 0;
      // Buffer dives during multi-port probing so phantom dives from a
      // wrong port are not dispatched to Flutter.
      ctx->buffer_dives = TRUE;
      if (ports) {
        for (int i = 0; ports[i] != NULL; i++) {
          port_count++;
          clear_buffered_dives(ctx);
          SerialIoStream* serial_stream = serial_io_stream_new();
          if (!serial_io_stream_open(serial_stream, ports[i])) {
            g_string_append_printf(probe_log, "  %s: failed to open\n", ports[i]);
            serial_io_stream_free(serial_stream);
            continue;
          }

          io_callbacks = serial_io_stream_make_callbacks(serial_stream);
          serial_number = 0;
          firmware_version = 0;
          clock_sync = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
          memset(error_buf, 0, sizeof(error_buf));

          rc = libdc_download_run(
              session,
              td->vendor, td->product, td->model,
              transport_flag,
              &io_callbacks,
              fp_data, fp_size,
              td->sync_clock ? 1 : 0,
              &dl_callbacks,
              &serial_number, &firmware_version, &clock_sync,
              error_buf, sizeof(error_buf));

          serial_io_stream_free(serial_stream);
          found = TRUE;

          if (rc == 0 || rc == LIBDC_STATUS_CANCELLED) {
            break;
          }
          g_string_append_printf(probe_log, "  %s: download failed (rc=%d)\n", ports[i], rc);
        }
      }

      // Flush or discard buffered dives based on result.
      if (rc == 0) {
        flush_buffered_dives(ctx);
      } else {
        clear_buffered_dives(ctx);
      }
      ctx->buffer_dives = FALSE;

      if (!found) {
        if (port_count == 0) {
          send_error_from_thread(ctx, "no_serial_ports",
              "No USB serial ports found. Is the dive computer connected and powered on?");
          g_free(fp_data);
          return;
        } else {
          probe_msg = g_strdup_printf(
              "No dive computer found. Ports tried:\n%s", probe_log->str);
        }
      } else if (rc != 0 && probe_log->len > 0) {
        probe_msg = g_strdup_printf(
            "No dive computer found. Ports tried:\n%s", probe_log->str);
      }
    }

    if (probe_msg != NULL) {
      send_error_from_thread(ctx, "connect_failed", probe_msg);
      g_free(probe_msg);
      g_free(fp_data);
      return;
    }
  }

  g_free(fp_data);

  if (rc != 0) {
    gchar* msg = (error_buf[0] != '\0')
        ? g_strdup(error_buf)
        : g_strdup_printf("Download failed with code %d", rc);
    send_error_from_thread(ctx, "download_error", msg);
    g_free(msg);
  } else {
    // Report completion with device info.
    gchar* serial_str = (serial_number != 0)
        ? g_strdup_printf("%u", serial_number) : nullptr;
    gchar* firmware_str = (firmware_version != 0)
        ? g_strdup_printf("%u", firmware_version) : nullptr;

    // Null means no sync was requested, so the Dart side shows no line.
    gchar* clock_sync_str = (clock_sync != LIBDC_CLOCK_SYNC_NOT_REQUESTED)
        ? g_strdup(libdc_clock_sync_status_name(clock_sync)) : nullptr;

    // The model the device named about itself (issue #422), read before the
    // session is freed.
    char reported_product[64] = {0};
    unsigned int reported_model = 0;
    gboolean has_reported = libdc_download_session_reported_device(
        session, reported_product, sizeof(reported_product),
        &reported_model) != 0;

    struct CompleteData {
        LibdivecomputerPluginDiveComputerFlutterApi* api;
        gchar* serial;
        gchar* firmware;
        gchar* clock_sync;
        gchar* reported_product;
        gboolean has_reported;
        int64_t reported_model;
    };
    auto* cd = new CompleteData{flutter_api_ref(ctx),
                                g_strdup(serial_str), g_strdup(firmware_str),
                                g_strdup(clock_sync_str),
                                has_reported ? g_strdup(reported_product)
                                             : nullptr,
                                has_reported,
                                static_cast<int64_t>(reported_model)};
    g_idle_add([](gpointer data) -> gboolean {
        auto* d = static_cast<CompleteData*>(data);
        libdivecomputer_plugin_dive_computer_flutter_api_on_download_complete(
            d->api, 0, d->serial, d->firmware, d->clock_sync,
            d->reported_product,
            d->has_reported ? &d->reported_model : nullptr,
            nullptr, nullptr, nullptr);
        g_free(d->serial);
        g_free(d->firmware);
        g_free(d->clock_sync);
        g_free(d->reported_product);
        g_object_unref(d->api);
        delete d;
        return G_SOURCE_REMOVE;
    }, cd);
    g_free(clock_sync_str);

    g_free(serial_str);
    g_free(firmware_str);
  }

  if (ble_stream != nullptr) release_ble_stream(ctx, ble_stream);
}

static gpointer download_thread_func(gpointer data) {
  auto* td = static_cast<DownloadThreadData*>(data);
  HostApiContext* ctx = td->ctx;

  // Let the download this one replaced finish first: it has been cancelled,
  // and its teardown disconnects the device this one may be about to use.
  if (td->previous_thread != nullptr) g_thread_join(td->previous_thread);

  run_download(ctx, td, td->session);

  // Withdraw the session unless a newer download has replaced it, then free it.
  g_mutex_lock(&ctx->download_mutex);
  if (ctx->session == td->session) ctx->session = nullptr;
  g_mutex_unlock(&ctx->download_mutex);
  libdc_download_session_free(td->session);

  download_thread_data_free(td);
  return nullptr;
}

// --- VTable implementations ---

static void handle_get_device_descriptors(
    LibdivecomputerPluginDiveComputerHostApiResponseHandle* response_handle,
    gpointer user_data) {
  libdc_descriptor_iterator_t* iter = libdc_descriptor_iterator_new();
  if (iter == nullptr) {
    libdivecomputer_plugin_dive_computer_host_api_respond_error_get_device_descriptors(
        response_handle, "internal_error",
        "Failed to create descriptor iterator", nullptr);
    return;
  }

  FlValue* descriptors = fl_value_new_list();
  libdc_descriptor_info_t info;
  int rc;
  while ((rc = libdc_descriptor_iterator_next(iter, &info)) == 0) {
    FlValue* transports = transports_to_fl_value(info.transports);
    LibdivecomputerPluginDeviceDescriptor* desc =
        libdivecomputer_plugin_device_descriptor_new(
            info.vendor, info.product,
            static_cast<int64_t>(info.model), transports,
            info.delivers_oldest_first ? TRUE : FALSE);
    fl_value_unref(transports);
    fl_value_append_take(descriptors,
                         fl_value_new_custom_object(130, G_OBJECT(desc)));
    g_object_unref(desc);
  }
  libdc_descriptor_iterator_free(iter);

  libdivecomputer_plugin_dive_computer_host_api_respond_get_device_descriptors(
      response_handle, descriptors);
  fl_value_unref(descriptors);
}

static void handle_start_discovery(
    LibdivecomputerPluginTransportType transport,
    LibdivecomputerPluginDiveComputerHostApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);

  switch (transport) {
    case LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_BLE: {
      // A new scan replaces a running one.
      stop_ble_scanner(ctx);
      ctx->ble_scanner = ble_scanner_new();
      ble_scanner_set_callbacks(ctx->ble_scanner,
                                on_ble_device_discovered,
                                on_ble_scan_complete,
                                ctx);
      if (!ble_scanner_start(ctx->ble_scanner)) {
        libdivecomputer_plugin_dive_computer_host_api_respond_error_start_discovery(
            response_handle, "ble_error",
            "Failed to start BLE discovery", nullptr);
        return;
      }
      libdivecomputer_plugin_dive_computer_host_api_respond_start_discovery(
          response_handle);
      break;
    }

    case LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_SERIAL:
    case LIBDIVECOMPUTER_PLUGIN_TRANSPORT_TYPE_USB: {
      // Clean up any previous scanner.
      if (ctx->serial_scanner != nullptr) {
        serial_scanner_free(ctx->serial_scanner);
      }
      ctx->serial_scanner = serial_scanner_new();
      serial_scanner_set_callbacks(ctx->serial_scanner,
                                   on_serial_device_discovered,
                                   on_serial_scan_complete,
                                   ctx);
      serial_scanner_start(ctx->serial_scanner);
      libdivecomputer_plugin_dive_computer_host_api_respond_start_discovery(
          response_handle);
      break;
    }

    default:
      libdivecomputer_plugin_dive_computer_host_api_respond_error_start_discovery(
          response_handle, "unsupported_transport",
          "Transport not supported on Linux", nullptr);
      break;
  }
}

static LibdivecomputerPluginDiveComputerHostApiStopDiscoveryResponse*
handle_stop_discovery(gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);

  stop_ble_scanner(ctx);
  if (ctx->serial_scanner != nullptr) {
    serial_scanner_stop(ctx->serial_scanner);
    serial_scanner_free(ctx->serial_scanner);
    ctx->serial_scanner = nullptr;
  }

  return libdivecomputer_plugin_dive_computer_host_api_stop_discovery_response_new();
}

static void handle_start_download(
    LibdivecomputerPluginDiscoveredDevice* device,
    const gchar* fingerprint,
    gboolean sync_clock,
    int64_t* cutoff_seconds,
    LibdivecomputerPluginDiveComputerHostApiResponseHandle* response_handle,
    gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);

  // Acknowledge start immediately.
  libdivecomputer_plugin_dive_computer_host_api_respond_start_download(
      response_handle);

  // Build thread data from the discovered device.
  auto* td = new DownloadThreadData();
  td->ctx = host_api_context_ref(ctx);
  td->vendor = g_strdup(
      libdivecomputer_plugin_discovered_device_get_vendor(device));
  td->product = g_strdup(
      libdivecomputer_plugin_discovered_device_get_product(device));
  td->model = static_cast<guint32>(
      libdivecomputer_plugin_discovered_device_get_model(device));
  td->address = g_strdup(
      libdivecomputer_plugin_discovered_device_get_address(device));
  td->transport =
      libdivecomputer_plugin_discovered_device_get_transport(device);
  td->fingerprint = (fingerprint != NULL) ? g_strdup(fingerprint) : NULL;
  td->sync_clock = sync_clock;

  // Create the session here, before the thread, so a Cancel that arrives as
  // soon as the start is acknowledged still has a session to stop. It holds a
  // dc_context_t (logging) and the cancelled flag, and is reused across the
  // libdc_download_run calls of a multi-port probe; each call creates its own
  // internal state.
  td->session = libdc_download_session_new();
  if (td->session == nullptr) {
    send_error_from_thread(ctx, "session_error",
                           "Failed to create download session");
    download_thread_data_free(td);
    return;
  }
  // A newest-first download ends once its dives reach the cutoff
  // (issue #5820); every run of a multi-port probe honours it.
  if (cutoff_seconds != nullptr) {
    libdc_download_session_set_cutoff(
        td->session, static_cast<long long>(*cutoff_seconds));
  }
  // A download still unwinding from a cancel is stopped (again, harmlessly)
  // and handed to this one to join, so attempts never overlap.
  g_mutex_lock(&ctx->download_mutex);
  if (ctx->session != nullptr) libdc_download_cancel(ctx->session);
  ctx->session = td->session;
  g_mutex_unlock(&ctx->download_mutex);
  td->previous_thread = ctx->download_thread;

  // Spawn download thread.
  ctx->download_thread = g_thread_new("dc-download", download_thread_func, td);
}

static LibdivecomputerPluginDiveComputerHostApiCancelDownloadResponse*
handle_cancel_download(gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);

  g_mutex_lock(&ctx->download_mutex);
  if (ctx->session != nullptr) {
    libdc_download_cancel(ctx->session);
  }
  g_mutex_unlock(&ctx->download_mutex);

  return libdivecomputer_plugin_dive_computer_host_api_cancel_download_response_new();
}

static LibdivecomputerPluginDiveComputerHostApiSubmitPinCodeResponse*
handle_submit_pin_code(
    const gchar* pin_code,
    gpointer user_data) {
  auto* ctx = static_cast<HostApiContext*>(user_data);
  g_mutex_lock(&ctx->download_mutex);
  if (ctx->ble_stream != nullptr) {
    ble_io_stream_submit_pin(ctx->ble_stream, pin_code);
  }
  g_mutex_unlock(&ctx->download_mutex);
  return libdivecomputer_plugin_dive_computer_host_api_submit_pin_code_response_new();
}

static LibdivecomputerPluginDiveComputerHostApiGetLibdivecomputerVersionResponse*
handle_get_libdivecomputer_version(gpointer user_data) {
  const char* version = libdc_get_version();
  return libdivecomputer_plugin_dive_computer_host_api_get_libdivecomputer_version_response_new(
      version);
}

static void handle_parse_raw_dive_data(
    const gchar* vendor,
    const gchar* product,
    int64_t model,
    const uint8_t* data,
    size_t data_length,
    LibdivecomputerPluginDiveComputerHostApiResponseHandle* response_handle,
    gpointer user_data) {
  // model arrives as an int64 across the Pigeon boundary but libdivecomputer
  // expects an unsigned int descriptor id. Reject out-of-range values up front
  // so a corrupt model yields a clear error instead of a silently wrapped cast
  // and a misleading "no descriptor" failure downstream.
  if (model < 0 || model > static_cast<int64_t>(UINT_MAX)) {
    g_autofree gchar* msg = g_strdup_printf(
        "Invalid dive computer model number: %" G_GINT64_FORMAT, model);
    libdivecomputer_plugin_dive_computer_host_api_respond_error_parse_raw_dive_data(
        response_handle, "PARSE_ERROR", msg, nullptr);
    return;
  }

  libdc_parsed_dive_t dive = {};
  char error_buf[256] = {};

  int rc = libdc_parse_raw_dive(
      vendor, product, static_cast<unsigned int>(model),
      data, static_cast<unsigned int>(data_length),
      &dive, error_buf, sizeof(error_buf));

  if (rc != 0) {
    // Only samples and events are heap-allocated; gasmixes, tanks and
    // fingerprint are inline arrays.
    free(dive.samples);
    free(dive.events);
    g_autofree gchar* msg =
        g_strdup_printf("Failed to parse raw dive data: %s", error_buf);
    libdivecomputer_plugin_dive_computer_host_api_respond_error_parse_raw_dive_data(
        response_handle, "PARSE_ERROR", msg, nullptr);
    return;
  }

  LibdivecomputerPluginParsedDive* parsed = convert_parsed_dive(&dive);
  free(dive.samples);
  free(dive.events);

  if (parsed == nullptr) {
    libdivecomputer_plugin_dive_computer_host_api_respond_error_parse_raw_dive_data(
        response_handle, "PARSE_ERROR",
        "Failed to convert parsed dive data", nullptr);
    return;
  }

  libdivecomputer_plugin_dive_computer_host_api_respond_parse_raw_dive_data(
      response_handle, parsed);
  g_object_unref(parsed);
}

// --- Public registration ---

void dive_computer_host_api_impl_register(FlBinaryMessenger* messenger) {
  auto* ctx = new HostApiContext();
  ctx->messenger = messenger;
  ctx->flutter_api =
      libdivecomputer_plugin_dive_computer_flutter_api_new(messenger, nullptr);
  ctx->ble_scanner = nullptr;
  ctx->serial_scanner = nullptr;
  g_mutex_init(&ctx->download_mutex);
  ctx->ble_stream = nullptr;
  ctx->session = nullptr;
  ctx->download_thread = nullptr;
  ctx->ref_count = 1;
  libdc_set_log_callback(forward_libdc_log, ctx);

  static const LibdivecomputerPluginDiveComputerHostApiVTable vtable = {
      .get_device_descriptors = handle_get_device_descriptors,
      .start_discovery = handle_start_discovery,
      .stop_discovery = handle_stop_discovery,
      .start_download = handle_start_download,
      .cancel_download = handle_cancel_download,
      .submit_pin_code = handle_submit_pin_code,
      .get_libdivecomputer_version = handle_get_libdivecomputer_version,
      .parse_raw_dive_data = handle_parse_raw_dive_data,
  };

  libdivecomputer_plugin_dive_computer_host_api_set_method_handlers(
      messenger, nullptr, &vtable, ctx, host_api_context_free);
}
