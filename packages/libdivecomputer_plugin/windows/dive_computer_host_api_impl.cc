#include "dive_computer_host_api_impl.h"

#include "ble_connect_failure.h"
#include "dive_converter.h"
#include "native_logger.h"
#include "serial_scanner.h"
#include "usbhid_enumerator.h"

#include <climits>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

constexpr wchar_t kDispatchWindowClass[] =
    L"LibdivecomputerPluginDispatchWindow";

// Private to the plugin's own message-only window, so it cannot collide
// with the WM_APP offsets other plugins post to the runner's top-level
// window (see windows/runner/flutter_window.cpp).
constexpr UINT kRunPendingTasksMessage = WM_APP;

}  // namespace

namespace libdivecomputer_plugin {

// The libdc_set_log_callback target. Runs on whichever thread logs, mostly
// the download thread; NativeLogger posts each line to the platform thread.
// libdc_log_level_exported keeps it to a few lines per download.
static void ForwardLibdcLog(int level, const char* message, void*) {
    if (message == nullptr || !libdc_log_level_exported(level)) return;
    // An exception must not unwind into libdivecomputer's C frames.
    try {
        switch (level) {
            case 1:
                NativeLogger::Error("LDC", message);
                break;
            case 2:
                NativeLogger::Warn("LDC", message);
                break;
            default:
                NativeLogger::Info("LDC", message);
                break;
        }
    } catch (...) {
    }
}

DiveComputerHostApiImpl::DiveComputerHostApiImpl(
    flutter::BinaryMessenger* messenger)
    : flutter_api_(
          std::make_unique<DiveComputerFlutterApi>(messenger)) {
    // Registration runs on the platform thread, so this window, and every
    // message posted to it, belongs to that thread's message loop.
    HINSTANCE instance = GetModuleHandle(nullptr);
    WNDCLASSEXW window_class = {};
    window_class.cbSize = sizeof(window_class);
    window_class.lpfnWndProc = &DiveComputerHostApiImpl::DispatchWindowProc;
    window_class.hInstance = instance;
    window_class.lpszClassName = kDispatchWindowClass;
    // Fails with ERROR_CLASS_ALREADY_EXISTS for a second engine, which can
    // reuse the class as is.
    RegisterClassExW(&window_class);
    dispatch_window_ =
        CreateWindowExW(0, kDispatchWindowClass, L"", 0, 0, 0, 0, 0,
                        HWND_MESSAGE, nullptr, instance, nullptr);
    if (dispatch_window_) {
        SetWindowLongPtrW(dispatch_window_, GWLP_USERDATA,
                          reinterpret_cast<LONG_PTR>(this));
    }

    NativeLogger::SetFlutterApi(
        flutter_api_.get(), [this](std::function<void()> task) {
            PostToPlatformThread(std::move(task));
        });
    // libdivecomputer's errors and warnings and the wrapper's
    // once-per-download summary lines (where a download resumed, the
    // cutoff that ended it; issue #5820) reach the debug log the way they
    // do on the other platforms. The per-packet INFO dumps stay out:
    // each line queues a platform-thread task.
    libdc_set_log_callback(ForwardLibdcLog, nullptr);
    garmin_mtp_ = std::make_unique<garmin_mtp::GarminMtpHostApiImpl>(
        [this](std::function<void()> task) {
            PostToPlatformThread(std::move(task));
        });
    garmin_mtp::GarminMtpHostApi::SetUp(messenger, garmin_mtp_.get());

    if (!dispatch_window_) {
        NativeLogger::Error("APP",
                            "Could not create the dispatch window; callbacks "
                            "will run on the calling thread");
    }
}

DiveComputerHostApiImpl::~DiveComputerHostApiImpl() {
    {
        // Under the lock PostToPlatformThread checks it under: once this is
        // set, no callback can be between its check and its post, so the
        // window below cannot go while one is still about to use it.
        std::lock_guard<std::mutex> lock(task_mutex_);
        shutting_down_ = true;
    }
    // Their callbacks capture `this` and post through the dispatch window,
    // so both stop before it goes: the serial scanner joins its thread, the
    // BLE scanner revokes its watcher handlers.
    ble_scanner_.reset();
    serial_scanner_.reset();
    // Joins the MTP worker, which posts its replies the same way.
    garmin_mtp_.reset();
    if (download_thread_.joinable()) {
        download_thread_.join();
    }
    if (dispatch_window_) {
        // A wakeup still in the queue must not reach a destroyed object.
        SetWindowLongPtrW(dispatch_window_, GWLP_USERDATA, 0);
        DestroyWindow(dispatch_window_);
        dispatch_window_ = nullptr;
    }
    // After the download thread is joined, so nothing can be mid-log, and
    // before flutter_api_ is destroyed with this object.
    libdc_set_log_callback(nullptr, nullptr);
    NativeLogger::SetFlutterApi(nullptr);
}

LRESULT CALLBACK DiveComputerHostApiImpl::DispatchWindowProc(HWND hwnd,
                                                             UINT message,
                                                             WPARAM wparam,
                                                             LPARAM lparam) {
    if (message == kRunPendingTasksMessage) {
        auto* self = reinterpret_cast<DiveComputerHostApiImpl*>(
            GetWindowLongPtrW(hwnd, GWLP_USERDATA));
        if (self) self->RunPendingTasks();
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

void DiveComputerHostApiImpl::PostToPlatformThread(
    std::function<void()> task) {
    {
        // The check, the push and the post all under the lock the destructor
        // sets shutting_down_ under, so the window outlives every post.
        std::lock_guard<std::mutex> lock(task_mutex_);
        if (shutting_down_) return;
        if (dispatch_window_) {
            pending_tasks_.push(std::move(task));
            // A failed post stays unpending, so the next task retries it.
            if (!wakeup_pending_) {
                wakeup_pending_ = PostMessageW(dispatch_window_,
                                               kRunPendingTasksMessage, 0,
                                               0) != 0;
            }
            return;
        }
    }
    // Only when the window could not be created (logged above); running
    // inline beats dropping the call. Outside the lock: the task can log,
    // and logging posts through here again.
    task();
}

void DiveComputerHostApiImpl::RunPendingTasks() {
    std::queue<std::function<void()>> tasks;
    {
        std::lock_guard<std::mutex> lock(task_mutex_);
        std::swap(tasks, pending_tasks_);
        // Cleared with the swap: a task queued from here on, even by one of
        // the tasks below, needs a wakeup of its own.
        wakeup_pending_ = false;
    }
    while (!tasks.empty()) {
        tasks.front()();
        tasks.pop();
    }
}

void DiveComputerHostApiImpl::GetDeviceDescriptors(
    std::function<void(ErrorOr<flutter::EncodableList> reply)> result) {
    libdc_descriptor_iterator_t* iter = libdc_descriptor_iterator_new();
    if (iter == nullptr) {
        result(FlutterError("internal_error",
                            "Failed to create descriptor iterator"));
        return;
    }

    flutter::EncodableList descriptors;
    libdc_descriptor_info_t info;
    int rc;
    while ((rc = libdc_descriptor_iterator_next(iter, &info)) == 0) {
        flutter::EncodableList transports;
        if (info.transports & LIBDC_TRANSPORT_BLE) {
            transports.push_back(
                flutter::CustomEncodableValue(TransportType::kBle));
        }
        // USB HID is reported as USB, which is the cable the user is
        // holding; the app has no separate HID transfer mode and does not
        // want one.
        //
        // It was suppressed until issue #1271, because advertising a
        // transport with nothing behind it sent HID-only devices (the Suunto
        // EON Steel family) into the serial path's "No USB serial ports
        // found" dead end (#143). UsbHidIoStream is that missing transport,
        // so the bit can be told the truth again.
        if (info.transports & (LIBDC_TRANSPORT_USB | LIBDC_TRANSPORT_USBHID)) {
            transports.push_back(
                flutter::CustomEncodableValue(TransportType::kUsb));
        }
        if (info.transports & LIBDC_TRANSPORT_SERIAL) {
            transports.push_back(
                flutter::CustomEncodableValue(TransportType::kSerial));
        }
        if (info.transports & LIBDC_TRANSPORT_IRDA) {
            transports.push_back(
                flutter::CustomEncodableValue(TransportType::kInfrared));
        }

        descriptors.push_back(flutter::CustomEncodableValue(DeviceDescriptor(
            std::string(info.vendor), std::string(info.product),
            static_cast<int64_t>(info.model), transports,
            info.delivers_oldest_first != 0)));
    }
    libdc_descriptor_iterator_free(iter);

    result(descriptors);
}

void DiveComputerHostApiImpl::StartDiscovery(
    const TransportType& transport,
    std::function<void(std::optional<FlutterError> reply)> result) {
    switch (transport) {
        case TransportType::kBle: {
            ble_scanner_ = std::make_unique<BleScanner>();
            ble_scanner_->SetOnDeviceDiscovered(
                [this](DiscoveredDevice device) {
                    PostToPlatformThread([this, device = std::move(device)] {
                        flutter_api_->OnDeviceDiscovered(
                            device, [] {}, [](const auto&) {});
                    });
                });
            ble_scanner_->SetOnComplete([this]() {
                PostToPlatformThread([this] {
                    flutter_api_->OnDiscoveryComplete(
                        [] {}, [](const auto&) {});
                });
            });
            std::optional<BleScanner::StartFailure> failure =
                ble_scanner_->Start();
            if (failure.has_value()) {
                ble_scanner_.reset();
                // The Dart side matches bluetooth_unavailable to tell the user
                // Bluetooth is off, rather than showing the HRESULT (issue
                // #2507). Any other refusal keeps Android's generic code.
                if (failure->radio_unavailable) {
                    result(FlutterError(
                        "bluetooth_unavailable",
                        "Bluetooth is unavailable: " + failure->reason));
                } else {
                    result(FlutterError(
                        "discovery_error",
                        "Failed to start discovery: " + failure->reason));
                }
                break;
            }
            result(std::nullopt);
            break;
        }
        case TransportType::kSerial:
        case TransportType::kUsb: {
            serial_scanner_ = std::make_unique<SerialScanner>();
            serial_scanner_->SetOnDeviceDiscovered(
                [this](DiscoveredDevice device) {
                    PostToPlatformThread([this, device = std::move(device)] {
                        flutter_api_->OnDeviceDiscovered(
                            device, [] {}, [](const auto&) {});
                    });
                });
            serial_scanner_->SetOnComplete([this]() {
                PostToPlatformThread([this] {
                    flutter_api_->OnDiscoveryComplete(
                        [] {}, [](const auto&) {});
                });
            });
            serial_scanner_->Start();
            result(std::nullopt);
            break;
        }
        default:
            result(FlutterError("unsupported_transport",
                                "Transport not yet supported on Windows"));
            break;
    }
}

std::optional<FlutterError> DiveComputerHostApiImpl::StopDiscovery() {
    if (ble_scanner_) {
        ble_scanner_->Stop();
        ble_scanner_.reset();
    }
    if (serial_scanner_) {
        serial_scanner_->Stop();
        serial_scanner_.reset();
    }
    return std::nullopt;
}

void DiveComputerHostApiImpl::StartDownload(
    const DiscoveredDevice& device,
    const std::string* fingerprint,
    bool sync_clock,
    const int64_t* cutoff_seconds,
    std::function<void(std::optional<FlutterError> reply)> result) {
    // Acknowledge start immediately.
    result(std::nullopt);

    // Join any previous download thread.
    if (download_thread_.joinable()) {
        download_thread_.join();
    }
    // Cleared here, before the thread exists, rather than inside it: a
    // cancel that arrives before the download thread reaches its connect
    // would otherwise be wiped out and the connect would wait out its
    // retry window anyway.
    connect_cancelled_.store(false);

    // Copy device and fingerprint for the background thread (pointer would dangle).
    DiscoveredDevice device_copy = device;
    std::optional<std::string> fp_copy =
        fingerprint ? std::optional<std::string>(*fingerprint) : std::nullopt;
    std::optional<int64_t> cutoff_copy =
        cutoff_seconds ? std::optional<int64_t>(*cutoff_seconds) : std::nullopt;
    download_thread_ = std::thread(
        [this, dev = std::move(device_copy), fp = std::move(fp_copy), sync_clock,
         cutoff_copy]() {
            PerformDownload(dev, fp, sync_clock, cutoff_copy);
        });
}

std::optional<FlutterError> DiveComputerHostApiImpl::CancelDownload() {
    connect_cancelled_.store(true);
    if (download_session_) {
        libdc_download_cancel(download_session_);
    }
    return std::nullopt;
}

std::optional<FlutterError> DiveComputerHostApiImpl::SubmitPinCode(
    const std::string& pin_code) {
    if (ble_stream_) {
        ble_stream_->SubmitPinCode(pin_code);
    }
    return std::nullopt;
}

void DiveComputerHostApiImpl::ParseRawDiveData(
    const std::string& vendor,
    const std::string& product,
    int64_t model,
    const std::vector<uint8_t>& data,
    std::function<void(ErrorOr<ParsedDive> reply)> result) {
    // model arrives as an int64 across the Pigeon boundary but libdivecomputer
    // expects an unsigned int descriptor id. Reject out-of-range values up front
    // so a corrupt/unexpected model yields a clear error instead of a silently
    // wrapped cast and a misleading "no descriptor" failure downstream.
    // UINT_MAX (not std::numeric_limits::max()) avoids the windows.h max() macro,
    // and the signed 64-bit bound keeps the comparison free of /W4 warnings.
    constexpr int64_t kMaxModel = UINT_MAX;
    if (model < 0 || model > kMaxModel) {
        result(FlutterError(
            "PARSE_ERROR",
            "Invalid dive computer model number: " + std::to_string(model)));
        return;
    }

    libdc_parsed_dive_t dive = {};
    char error_buf[256] = {};

    int rc = libdc_parse_raw_dive(
        vendor.c_str(), product.c_str(),
        static_cast<unsigned int>(model),
        data.data(), static_cast<unsigned int>(data.size()),
        &dive, error_buf, sizeof(error_buf));

    if (rc != 0) {
        std::string msg = std::string("Failed to parse raw dive data: ") + error_buf;
        free(dive.samples);
        free(dive.events);
        result(FlutterError("PARSE_ERROR", msg));
        return;
    }

    auto parsed = ConvertParsedDive(dive);
    free(dive.samples);
    free(dive.events);
    result(parsed);
}

ErrorOr<std::string> DiveComputerHostApiImpl::GetLibdivecomputerVersion() {
    const char* version = libdc_get_version();
    return std::string(version);
}

// -- Private download implementation --

void DiveComputerHostApiImpl::PerformDownload(
    const DiscoveredDevice& device,
    const std::optional<std::string>& fingerprint,
    bool sync_clock,
    std::optional<int64_t> cutoff_seconds) {
    // Only the serial/USB and BLE paths below have a byte pipe, and the
    // routing further down treats everything that is not serial or USB as
    // BLE, so an infrared device would try to connect over Bluetooth.
    // Reject it as Android and Darwin do (issue #2841).
    if (device.transport() == TransportType::kInfrared) {
        PostToPlatformThread([this] {
            flutter_api_->OnError(
                DiveComputerError(
                    "unsupported_transport",
                    "Infrared transport is not supported on Windows"),
                [] {}, [](const auto&) {});
        });
        return;
    }

    // Create download session. The session holds a dc_context_t (logging) and a
    // cancelled flag. It is intentionally reused across multiple libdc_download_run
    // calls during multi-port probing — each call creates its own internal state.
    auto* session = libdc_download_session_new();
    if (!session) {
        PostToPlatformThread([this] {
            flutter_api_->OnError(
                DiveComputerError("session_failed",
                                  "Failed to create download session"),
                [] {}, [](const auto&) {});
        });
        return;
    }
    download_session_ = session;
    // A newest-first download ends once its dives reach the cutoff
    // (issue #5820); every run of a multi-port probe honours it.
    if (cutoff_seconds) {
        libdc_download_session_set_cutoff(
            session, static_cast<long long>(*cutoff_seconds));
    }

    // Set up download callbacks.
    // When probing multiple serial ports, dives are buffered to avoid
    // dispatching phantom dives from a wrong port to Flutter.
    struct DownloadContext {
        DiveComputerHostApiImpl* self;
        bool buffer_dives = false;
        std::vector<ParsedDive> buffered_dives;
    };
    DownloadContext dl_ctx{this};

    libdc_download_callbacks_t dl_callbacks = {};
    dl_callbacks.on_progress = [](unsigned int current, unsigned int maximum,
                                  void* ud) {
        auto* ctx = static_cast<DownloadContext*>(ud);
        auto* self = ctx->self;
        self->PostToPlatformThread([self, current, maximum] {
            self->flutter_api_->OnDownloadProgress(
                DownloadProgress(static_cast<int64_t>(current),
                                 static_cast<int64_t>(maximum),
                                 "downloading"),
                [] {}, [](const auto&) {});
        });
    };
    dl_callbacks.on_dive = [](const libdc_parsed_dive_t* dive, void* ud) {
        auto* ctx = static_cast<DownloadContext*>(ud);
        if (!dive) return;
        auto parsed = ConvertParsedDive(*dive);
        if (ctx->buffer_dives) {
            ctx->buffered_dives.push_back(std::move(parsed));
        } else {
            auto* self = ctx->self;
            self->PostToPlatformThread([self, parsed = std::move(parsed)] {
                self->flutter_api_->OnDiveDownloaded(
                    parsed, [] {}, [](const auto&) {});
            });
        }
    };
    dl_callbacks.userdata = &dl_ctx;

    // Map transport type.
    unsigned int transport_value = 0;
    switch (device.transport()) {
        case TransportType::kBle:
            transport_value = LIBDC_TRANSPORT_BLE;
            break;
        case TransportType::kUsb:
            transport_value = LIBDC_TRANSPORT_USB;
            break;
        case TransportType::kSerial:
            transport_value = LIBDC_TRANSPORT_SERIAL;
            break;
        case TransportType::kInfrared:
            transport_value = LIBDC_TRANSPORT_IRDA;
            break;
    }

    // Decode fingerprint from hex string.
    std::vector<unsigned char> fp_bytes;
    if (fingerprint.has_value() && !fingerprint->empty()) {
        const auto& hex = *fingerprint;
        for (size_t i = 0; i + 1 < hex.size(); i += 2) {
            fp_bytes.push_back(
                static_cast<unsigned char>(std::stoi(hex.substr(i, 2), nullptr, 16)));
        }
    }

    // Connect I/O transport and run download.
    int rc = -1;
    unsigned int serial = 0;
    unsigned int firmware = 0;
    libdc_clock_sync_status_t clock_sync = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
    char error_buf[256] = {};

    if (device.transport() == TransportType::kSerial ||
        device.transport() == TransportType::kUsb) {
        // One thing worth trying as the byte pipe for this download.
        //
        // The transport is carried per candidate rather than per download
        // because the drivers branch on it: a USB HID computer framed as
        // serial never completes its handshake.
        struct DownloadCandidate {
            bool is_hid = false;
            std::string port;
            UsbHidDevice hid;
            std::string label;
            unsigned int transport = LIBDC_TRANSPORT_SERIAL;
        };

        std::vector<DownloadCandidate> candidates;

        // USB HID computers first. A HID-only model (the Scubapro G2 family,
        // the Suunto EON Steel family) has no serial port to find, and
        // probing unrelated ports before it would write dive-computer
        // handshake bytes at hardware that is not the target (issue #1271).
        const unsigned int descriptor_transports = libdc_descriptor_transports(
            device.vendor().c_str(), device.product().c_str(),
            static_cast<unsigned int>(device.model()));
        const bool hid_capable =
            (descriptor_transports & LIBDC_TRANSPORT_USBHID) != 0;
        // Hardware whose only wired transport is HID. Probing serial ports for
        // it would write dive-computer handshake bytes at unrelated hardware
        // and could only ever fail, so the list stops at the HID candidates.
        const bool hid_only =
            hid_capable &&
            (descriptor_transports &
             (LIBDC_TRANSPORT_SERIAL | LIBDC_TRANSPORT_USB)) == 0;
        if (hid_capable) {
            auto hid_devices = EnumerateMatchingUsbHidDevices(
                [&device](unsigned short vendor_id, unsigned short product_id) {
                    return libdc_usbhid_match(
                               device.vendor().c_str(),
                               device.product().c_str(),
                               static_cast<unsigned int>(device.model()),
                               vendor_id, product_id) != 0;
                },
                nullptr);
            for (auto& hid : hid_devices) {
                DownloadCandidate candidate;
                candidate.is_hid = true;
                candidate.label = hid.DisplayName() + " (USB HID)";
                candidate.transport = LIBDC_TRANSPORT_USBHID;
                candidate.hid = std::move(hid);
                candidates.push_back(std::move(candidate));
            }
        }

        // Build list of candidate serial ports.
        if (!hid_only) {
            std::vector<std::string> ports_to_try;
            std::string address = device.address();
            bool is_com_port = (address.size() >= 4 &&
                _strnicmp(address.c_str(), "COM", 3) == 0 &&
                address[3] >= '0' && address[3] <= '9');

            if (is_com_port) {
                ports_to_try.push_back(address);
            } else {
                ports_to_try = EnumerateAvailableSerialPorts();
            }
            for (const auto& port : ports_to_try) {
                DownloadCandidate candidate;
                candidate.port = port;
                candidate.label = port;
                candidates.push_back(std::move(candidate));
            }
        }

        // Try each candidate with a full download attempt. Simply opening one
        // is not enough: many serial ports open successfully even when they
        // are not the target dive computer.
        std::string probe_log;
        bool any_opened = false;
        // Buffer dives when probing more than one candidate to avoid
        // dispatching phantom dives from a wrong one to Flutter.
        dl_ctx.buffer_dives = (candidates.size() > 1);
        for (const auto& candidate : candidates) {
            dl_ctx.buffered_dives.clear();

            libdc_io_callbacks_t io_callbacks = {};
            if (candidate.is_hid) {
                usbhid_stream_ = std::make_unique<UsbHidIoStream>();
                const std::string reason = usbhid_stream_->Open(candidate.hid);
                if (!reason.empty()) {
                    probe_log += "  " + candidate.label + ": " + reason + "\n";
                    usbhid_stream_.reset();
                    continue;
                }
                io_callbacks = usbhid_stream_->MakeCallbacks();
            } else {
                serial_stream_ = std::make_unique<SerialIoStream>();
                if (!serial_stream_->Open(candidate.port)) {
                    probe_log += "  " + candidate.label + ": failed to open\n";
                    serial_stream_.reset();
                    continue;
                }
                io_callbacks = serial_stream_->MakeCallbacks();
            }

            serial = 0;
            firmware = 0;
            clock_sync = LIBDC_CLOCK_SYNC_NOT_REQUESTED;
            memset(error_buf, 0, sizeof(error_buf));

            rc = libdc_download_run(
                session,
                device.vendor().c_str(), device.product().c_str(),
                static_cast<unsigned int>(device.model()),
                candidate.transport,
                &io_callbacks,
                fp_bytes.empty() ? nullptr : fp_bytes.data(),
                static_cast<unsigned int>(fp_bytes.size()),
                sync_clock ? 1 : 0,
                &dl_callbacks,
                &serial, &firmware, &clock_sync,
                error_buf, sizeof(error_buf));

            serial_stream_.reset();
            usbhid_stream_.reset();
            any_opened = true;

            if (rc == 0 || rc == LIBDC_STATUS_CANCELLED) {
                break;
            }
            probe_log += "  " + candidate.label + ": download failed (rc=" +
                         std::to_string(rc) + ")\n";
        }

        if (candidates.empty()) {
            // A HID-only model has no serial port to go looking for, so the
            // serial wording would send the user hunting for the wrong thing.
            const std::string code =
                hid_capable ? "no_usb_device" : "no_serial_ports";
            const std::string message =
                hid_capable
                    ? "No " + device.product() +
                          " found over USB. Is it connected to this computer "
                          "and powered on?"
                    : "No USB serial ports found. Is the dive computer "
                      "connected and powered on?";
            PostToPlatformThread([this, code, message] {
                flutter_api_->OnError(
                    DiveComputerError(code, message),
                    [] {}, [](const auto&) {});
            });
            libdc_download_session_free(session);
            download_session_ = nullptr;
            return;
        }

        // If auto-probe tried ports but all failed, include the log in the
        // error message so users can share it with developers.
        if (!any_opened || (rc != 0 && !probe_log.empty())) {
            std::string msg = probe_log.empty()
                ? "No dive computer found on any USB or serial connection."
                : "No dive computer found. Tried:\n" + probe_log;
            PostToPlatformThread([this, msg] {
                flutter_api_->OnError(
                    DiveComputerError("connect_failed", msg),
                    [] {}, [](const auto&) {});
            });
            libdc_download_session_free(session);
            download_session_ = nullptr;
            return;
        }

        // Flush buffered dives to Flutter after a successful probe.
        for (auto& dive : dl_ctx.buffered_dives) {
            PostToPlatformThread([this, dive] {
                flutter_api_->OnDiveDownloaded(
                    dive, [] {}, [](const auto&) {});
            });
        }
        dl_ctx.buffered_dives.clear();
        dl_ctx.buffer_dives = false;
    } else {
        // Bluetooth: LE, or Classic RFCOMM for a dual-mode computer whose LE
        // side Windows will not finish discovering (issue #4094).
        if (ble_scanner_) {
            ble_scanner_->Stop();
            ble_scanner_.reset();
        }

        const BluetoothConnection connection = ConnectBluetooth(device);
        if (!connection.connected) {
            PostToPlatformThread([this, connection] {
                flutter_api_->OnError(
                    DiveComputerError(connection.error_code,
                                      connection.error_message),
                    [] {}, [](const auto&) {});
            });
            libdc_download_session_free(session);
            download_session_ = nullptr;
            return;
        }

        libdc_io_callbacks_t io_callbacks =
            connection.classic ? classic_stream_->MakeCallbacks()
                               : ble_stream_->MakeCallbacks();

        // The Shearwater driver frames packets differently over BLE, so the
        // Classic stream has to be run as Bluetooth Classic.
        rc = libdc_download_run(
            session,
            device.vendor().c_str(), device.product().c_str(),
            static_cast<unsigned int>(device.model()),
            connection.classic ? LIBDC_TRANSPORT_BLUETOOTH : transport_value,
            &io_callbacks,
            fp_bytes.empty() ? nullptr : fp_bytes.data(),
            static_cast<unsigned int>(fp_bytes.size()),
            sync_clock ? 1 : 0,
            &dl_callbacks,
            &serial, &firmware, &clock_sync,
            error_buf, sizeof(error_buf));

        ble_stream_.reset();
        classic_stream_.reset();
    }

    // Format device info.
    std::optional<std::string> serial_str =
        (serial > 0) ? std::optional<std::string>(std::to_string(serial))
                     : std::nullopt;
    std::optional<std::string> firmware_str =
        (firmware > 0) ? std::optional<std::string>(std::to_string(firmware))
                       : std::nullopt;
    // Null means no sync was requested, so the Dart side shows no line.
    std::optional<std::string> clock_sync_str =
        (clock_sync != LIBDC_CLOCK_SYNC_NOT_REQUESTED)
            ? std::optional<std::string>(libdc_clock_sync_status_name(clock_sync))
            : std::nullopt;

    // The model the device named about itself (issue #422), read before the
    // session is freed.
    char reported_buf[64] = {};
    unsigned int reported_model_code = 0;
    std::optional<std::string> reported_product;
    std::optional<int64_t> reported_model;
    if (libdc_download_session_reported_device(session, reported_buf,
                                               sizeof(reported_buf),
                                               &reported_model_code) != 0) {
        reported_product = std::string(reported_buf);
        reported_model = static_cast<int64_t>(reported_model_code);
    }

    // Report completion or error.
    if (rc == 0 || rc == LIBDC_STATUS_CANCELLED) {
        PostToPlatformThread([this, serial_str, firmware_str, clock_sync_str,
                              reported_product, reported_model] {
            flutter_api_->OnDownloadComplete(
                0,
                serial_str ? &*serial_str : nullptr,
                firmware_str ? &*firmware_str : nullptr,
                clock_sync_str ? &*clock_sync_str : nullptr,
                reported_product ? &*reported_product : nullptr,
                reported_model ? &*reported_model : nullptr,
                [] {}, [](const auto&) {});
        });
    } else {
        std::string error_message(error_buf);
        PostToPlatformThread([this, error_message] {
            flutter_api_->OnError(
                DiveComputerError("download_error", error_message),
                [] {}, [](const auto&) {});
        });
    }

    // Cleanup.
    libdc_download_session_free(session);
    download_session_ = nullptr;
}

}  // namespace libdivecomputer_plugin
