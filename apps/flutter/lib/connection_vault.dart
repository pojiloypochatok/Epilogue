import 'dart:convert';

import 'package:flutter/services.dart';

import 'bridge.dart';
import 'config.dart';

class SavedConnections {
  const SavedConnections(this.connections, this.trustedHostKeys);
  final List<SourceSelection> connections;
  final Map<String, String> trustedHostKeys;
}

class ConnectionVault {
  static const _channel = MethodChannel('logfinder/vault');

  Future<SavedConnections> read() async {
    final payload = await _channel.invokeMethod<String>('read');
    if (payload == null) return const SavedConnections([], {});
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      throw const FormatException('Повреждены данные хранилища подключений');
    }
    if (decoded is! Json || decoded['version'] != 1) {
      throw const FormatException('Неизвестный формат хранилища подключений');
    }
    final connections = (decoded['connections'] as List<Object?>).map((value) {
      final entry = value as Json;
      return (
        config: SourceConfig(
          remote: entry['remote'] as bool,
          root: entry['root'] as String,
          host: entry['host'] as String,
          port: entry['port'] as int,
          user: entry['user'] as String,
          password: entry['password'] as String,
          key: entry['key'] as String,
          passphrase: entry['passphrase'] as String,
          limits: (entry['limits'] as Json).map(
            (key, value) => MapEntry(key, value as int),
          ),
        ),
        openFile: entry['openFile'] as bool,
      );
    }).toList();
    final trusted = (decoded['trustedHostKeys'] as Json).map(
      (key, value) => MapEntry(key, value as String),
    );
    return SavedConnections(connections, trusted);
  }

  Future<void> write(
    List<SourceSelection> connections,
    Map<String, String> trustedHostKeys,
  ) => _channel.invokeMethod<void>(
    'write',
    jsonEncode({
      'version': 1,
      'connections': [
        for (final selection in connections)
          {
            'remote': selection.config.remote,
            'root': selection.config.root,
            'host': selection.config.host,
            'port': selection.config.port,
            'user': selection.config.user,
            'password': selection.config.password,
            'key': selection.config.key,
            'passphrase': selection.config.passphrase,
            'limits': selection.config.limits,
            'openFile': selection.openFile,
          },
      ],
      'trustedHostKeys': trustedHostKeys,
    }),
  );
}
