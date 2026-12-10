// Campi Anhalt App · AGPL-3.0-only
// Copyright © 2026 Leviora Studio and Jona Loreen Sommer

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Release and profile builds take `@xml/network_security_config` from
/// `src/main`; debug builds overlay their own copy from `src/debug`. The
/// release copy has to be in the repository, so a build from a clean checkout
/// finds it, and has to allow nothing but HTTPS against the system's
/// certificate authorities. A local development exception never belongs in it.
const String _release =
    'android/app/src/main/res/xml/network_security_config.xml';
const String _debug =
    'android/app/src/debug/res/xml/network_security_config.xml';
const String _manifest = 'android/app/src/main/AndroidManifest.xml';
const String _androidNamespace = 'http://schemas.android.com/apk/res/android';

XmlElement _root(String path) =>
    XmlDocument.parse(File(path).readAsStringSync()).rootElement;

void main() {
  test('the release configuration ships with the repository', () {
    expect(File(_release).existsSync(), isTrue);
    final List<String> ignored = File('../../.gitignore')
        .readAsLinesSync()
        .map((String line) => line.trim())
        .toList();
    expect(ignored, isNot(contains('apps/mobile/$_release')));
  });

  test('release builds allow HTTPS only, with system certificates only', () {
    final XmlElement config = _root(_release);

    expect(config.name.local, 'network-security-config');
    // A base configuration alone: no per-domain exception, no debug overrides.
    expect(
      config.childElements.map((XmlElement element) => element.name.local),
      <String>['base-config'],
    );
    final XmlElement base = config.getElement('base-config')!;
    expect(base.getAttribute('cleartextTrafficPermitted'), 'false');
    expect(
      base
          .findAllElements('certificates')
          .map((XmlElement element) => element.getAttribute('src')),
      <String>['system'],
    );
  });

  test('debug builds allow cleartext only to this machine', () {
    final XmlElement config = _root(_debug);
    final Set<String> cleartextHosts = <String>{
      for (final XmlElement domainConfig in config.findElements(
        'domain-config',
      ))
        if (domainConfig.getAttribute('cleartextTrafficPermitted') == 'true')
          for (final XmlElement domain in domainConfig.findElements('domain'))
            domain.innerText.trim(),
    };

    expect(
      config
          .getElement('base-config')
          ?.getAttribute('cleartextTrafficPermitted'),
      'false',
    );
    expect(cleartextHosts, isNotEmpty);
    expect(
      cleartextHosts.difference(<String>{'localhost', '127.0.0.1', '10.0.2.2'}),
      isEmpty,
    );
  });

  test('the manifest uses that configuration and forbids cleartext', () {
    final XmlElement application = _root(_manifest).getElement('application')!;

    expect(
      application.getAttribute(
        'networkSecurityConfig',
        namespaceUri: _androidNamespace,
      ),
      '@xml/network_security_config',
    );
    expect(
      application.getAttribute(
        'usesCleartextTraffic',
        namespaceUri: _androidNamespace,
      ),
      'false',
    );
  });
}
