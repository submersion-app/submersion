import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/data/services/ssi_site_page_reader.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/ssi_site_reference.dart';

const _id = '107845';
const _pageUrl =
    'https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845';

/// The block SSI served for the site on 2026-12-25, its description cut.
const _real =
    '{"@type":"Place","@id":"https://www.scubago.com/explore/divesite/laje-dois-irmos-107845","name":"Laje Dois Irmãos","url":"https://www.scubago.com/en/explore/divesite/laje-dois-irmos-107845","geo":{"@type":"GeoCoordinates","latitude":-3.8481,"longitude":-32.4408},"description":"A point much visited by accredited divers.","image":"https://cdn.divessi.com/cached/divesites/10/78/45/images/x.png/800.jpg","containedInPlace":{"@type":"Place","name":"Fernando de Noronha","url":"https://www.scubago.com/en/explore/destination/fernando-de-noronha-9749789"},"@context":"https://schema.org"}';

String _script(String body) =>
    '<script type="application/ld+json">$body</script>';

String _page(String jsonLd) =>
    '<html><head>${_script(jsonLd)}</head><body></body></html>';

/// The real place with [changes] laid over it; a null value drops the key.
Map<String, Object?> _place([Map<String, Object?> changes = const {}]) {
  final place = jsonDecode(_real) as Map<String, Object?>;
  for (final MapEntry(:key, :value) in changes.entries) {
    if (value == null) {
      place.remove(key);
    } else {
      place[key] = value;
    }
  }
  return place;
}

String _pageOf(Object? json) => _page(jsonEncode(json));

/// Reading a dive site from its page on SSI's locator (issue #5659).
void main() {
  test('reads the name, the position and the address of a real page', () {
    final site = readSsiSitePage(_page(_real), id: _id)!;

    expect(site.id, _id);
    expect(site.name, 'Laje Dois Irmãos');
    expect(site.location, const GeoPoint(-3.8481, -32.4408));
    expect(site.pageUrl, Uri.parse(_pageUrl));
  });

  group('finds the place', () {
    const breadcrumbs = {'@type': 'BreadcrumbList', 'name': 'Brazil'};

    test('in a list', () {
      final site = readSsiSitePage(_pageOf([breadcrumbs, _place()]), id: _id);
      expect(site?.name, 'Laje Dois Irmãos');
    });

    test('in a graph', () {
      final site = readSsiSitePage(
        _pageOf({
          '@context': 'https://schema.org',
          '@graph': [breadcrumbs, _place()],
        }),
        id: _id,
      );
      expect(site?.name, 'Laje Dois Irmãos');
    });

    test('ahead of a place that names no address, listed before it', () {
      const center = {
        '@type': 'Place',
        'name': 'Aguas Claras Dive Center',
        'geo': {'latitude': 1, 'longitude': 2},
      };
      final site = readSsiSitePage(
        _pageOf({
          '@graph': [center, _place()],
        }),
        id: _id,
      )!;
      expect(site.name, 'Laje Dois Irmãos');
      expect(site.location, const GeoPoint(-3.8481, -32.4408));
    });

    test('in a graph that is one object', () {
      final site = readSsiSitePage(_pageOf({'@graph': _place()}), id: _id);
      expect(site?.name, 'Laje Dois Irmãos');
    });

    test('in a graph inside a list', () {
      final site = readSsiSitePage(
        _pageOf([
          {
            '@context': 'https://schema.org',
            '@graph': [breadcrumbs, _place()],
          },
        ]),
        id: _id,
      );
      expect(site?.name, 'Laje Dois Irmãos');
    });

    test('in a script tag whose type is not quoted', () {
      const html = '<script type=application/ld+json>$_real</script>';
      expect(readSsiSitePage(html, id: _id)?.name, 'Laje Dois Irmãos');
    });

    test('or nothing, without failing, in data nested without end', () {
      final nested = '${'[' * 20000}${']' * 20000}';
      expect(readSsiSitePage(_page(nested), id: _id), isNull);
      final graphs = '${'{"@graph":' * 5000}1${'}' * 5000}';
      expect(readSsiSitePage(_page(graphs), id: _id), isNull);
    });

    test('among several types', () {
      final site = readSsiSitePage(
        _pageOf(
          _place({
            '@type': ['Place', 'TouristAttraction'],
          }),
        ),
        id: _id,
      );
      expect(site?.name, 'Laje Dois Irmãos');
    });

    test('after a block that is not JSON', () {
      final html = '<html>${_script('window.x = 1;')}${_script(_real)}</html>';
      expect(readSsiSitePage(html, id: _id)?.name, 'Laje Dois Irmãos');
    });

    test('whatever the case and quotes of the script tag', () {
      const html = "<SCRIPT defer TYPE='application/ld+json'>$_real</SCRIPT>";
      expect(readSsiSitePage(html, id: _id)?.name, 'Laje Dois Irmãos');
    });

    test('after scripts of other kinds, and with more in its own tag', () {
      const html =
          '<script>if (a < b) run();</script>'
          '<script src="x.js" type="module"></script >'
          '<script type="application/ld+json" data-n="1">$_real</script>';
      expect(readSsiSitePage(html, id: _id)?.name, 'Laje Dois Irmãos');
    });

    test('not in the text of another script', () {
      // To a browser this is one script, and what it holds is its text.
      final html =
          '<script>/*<script type="application/ld+json">'
          '${jsonEncode(_place({'name': 'Not the site'}))}</script>'
          '${_script(_real)}';
      expect(readSsiSitePage(html, id: _id)?.name, 'Laje Dois Irmãos');
    });
  });

  // The size of a real page. Read by scanning on from every tag again,
  // each of these took from ten seconds to most of a minute.
  group('gives up at once on a page of script tags', () {
    for (final (name, tag) in [
      ('that never close', '<script type=application/ld+json>'),
      ('that never end', '<script '),
      (
        'whose closing tags never end',
        '<script type=application/ld+json></script ',
      ),
    ]) {
      test(name, () {
        final html = tag * (400 * 1024 ~/ tag.length);
        final watch = Stopwatch()..start();

        expect(readSsiSitePage(html, id: _id), isNull);
        expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
      });
    }
  });

  group('the position', () {
    GeoPoint? locationOf(Object? geo) =>
        readSsiSitePage(_pageOf(_place({'geo': geo})), id: _id)!.location;

    test('is read from text', () {
      expect(
        locationOf({'latitude': '-3.8481', 'longitude': '-32.4408'}),
        const GeoPoint(-3.8481, -32.4408),
      );
    });

    test('is none, with the name kept, when the page gives none', () {
      final site = readSsiSitePage(_pageOf(_place({'geo': null})), id: _id)!;
      expect(site.location, isNull);
      expect(site.name, 'Laje Dois Irmãos');
    });

    test('is none when out of range', () {
      expect(locationOf({'latitude': 91, 'longitude': 10}), isNull);
      expect(locationOf({'latitude': 10, 'longitude': -181}), isNull);
    });

    test('is none with only half of it', () {
      expect(locationOf({'latitude': 10}), isNull);
      expect(locationOf({'longitude': 10}), isNull);
    });

    test('is none at 0, 0, which stands for unknown', () {
      expect(locationOf({'latitude': 0, 'longitude': 0}), isNull);
      expect(locationOf({'latitude': '0.0', 'longitude': '0'}), isNull);
    });

    test('is none when it is not a number', () {
      expect(locationOf({'latitude': 'north', 'longitude': 10}), isNull);
      expect(locationOf('somewhere'), isNull);
    });
  });

  group('the name', () {
    String? nameOf(Object? name) =>
        readSsiSitePage(_pageOf(_place({'name': name})), id: _id)!.name;

    test('reads as the diver would read it', () {
      expect(nameOf(' Tom &amp; Jerry&#39;s  Reef '), "Tom & Jerry's Reef");
      expect(nameOf('Caf&#xE9; &quot;Wall&quot; &lt;2&gt;'), 'Café "Wall" <2>');
    });

    test('holds nothing that text cannot be drawn from', () {
      // Written as JSON writes them: half of a surrogate pair, and a bell.
      final escape = String.fromCharCode(92);
      final fish = String.fromCharCode(0x1F41F);
      final name = readSsiSitePage(
        _page(
          '{"@type":"Place","name":"Reef ${escape}ud83d end${escape}u0007x $fish"}',
        ),
        id: _id,
      )!.name!;

      expect(name, 'Reef endx $fish');
      expect(utf8.decode(utf8.encode(name)), name);
    });

    test('is cut where no site name reaches', () {
      final name = nameOf('${'Reef ' * 200}end')!;
      expect(name.length, lessThanOrEqualTo(200));
      expect(name, startsWith('Reef Reef'));
      expect(name, isNot(endsWith(' ')));
      // Never through the middle of a character outside the basic plane.
      final fish = nameOf(String.fromCharCodes(List.filled(300, 0x1F41F)))!;
      expect(fish.runes.length, 200);
    });

    test('is none when blank or not text', () {
      expect(nameOf('   '), isNull);
      expect(nameOf(42), isNull);
    });
  });

  group('the address', () {
    Uri pageUrlOf(Object? url) => readSsiSitePage(
      _pageOf(_place({'url': url, '@id': null})),
      id: _id,
    )!.pageUrl;

    test('is the one the app asks when the page names none', () {
      expect(pageUrlOf(null), ssiSitePageUrl(_id));
    });

    test('keeps only the page, on the locator itself', () {
      expect(
        pageUrlOf(
          'https://cdn@scubago.com:8443/en/explore/divesite/laje-dois-irmos-107845?x=1#top',
        ),
        Uri.parse(_pageUrl),
      );
    });

    test('is the one the app asks when the page names another host', () {
      expect(pageUrlOf('https://example.org/x-107845'), ssiSitePageUrl(_id));
    });
  });

  group('is unreadable', () {
    test('with neither a name nor a position', () {
      final html = _pageOf(_place({'name': null, 'geo': null}));
      expect(readSsiSitePage(html, id: _id), isNull);
    });

    test('when the page is about another site', () {
      const other =
          'https://www.scubago.com/en/explore/divesite/twins-koh-tao-64407';
      final html = _pageOf(_place({'url': other, '@id': other}));
      expect(readSsiSitePage(html, id: _id), isNull);
    });

    // A page that says it is another site's is not this site's, whatever
    // else it lists: a marina with no address would be saved under the
    // site that was asked for.
    for (final (order, places) in [
      ('before', (Object other, Object marina) => [other, marina]),
      ('after', (Object other, Object marina) => [marina, other]),
    ]) {
      test('when it names another site $order a place with no address', () {
        const marina = {
          '@type': 'Place',
          'name': 'Porto de Santo Antonio',
          'geo': {'latitude': -3.83, 'longitude': -32.4},
        };
        final other = _place({
          'name': 'Pedras Secas',
          '@id': null,
          'url':
              'https://www.scubago.com/en/explore/divesite/pedras-secas-64407',
        });

        expect(
          readSsiSitePage(_pageOf(places(other, marina)), id: _id),
          isNull,
        );
        expect(
          readSsiSitePage(_pageOf({'@graph': places(other, marina)}), id: _id),
          isNull,
        );
      });
    }

    test('but not for the destination a place with no address lies in', () {
      const destination = {
        '@type': 'Place',
        'name': 'Fernando de Noronha',
        'url':
            'https://www.scubago.com/en/explore/destination/fernando-de-noronha-9749789',
      };
      final site = readSsiSitePage(
        _pageOf([
          destination,
          _place({'url': null, '@id': null}),
        ]),
        id: _id,
      );

      expect(site?.name, 'Laje Dois Irmãos');
      expect(site?.pageUrl, ssiSitePageUrl(_id));
    });

    test('when the place is a destination', () {
      const destination =
          'https://www.scubago.com/en/explore/destination/fernando-de-noronha-9749789';
      final html = _pageOf(_place({'url': destination, '@id': null}));
      expect(readSsiSitePage(html, id: _id), isNull);
    });

    test('when the place is not a Place', () {
      final html = _pageOf(_place({'@type': 'WebPage'}));
      expect(readSsiSitePage(html, id: _id), isNull);
    });

    test('with no block, or no page', () {
      expect(readSsiSitePage('<html><body>404</body></html>', id: _id), isNull);
      expect(readSsiSitePage('', id: _id), isNull);
    });
  });
}
