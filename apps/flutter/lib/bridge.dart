import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

typedef Json = Map<String, Object?>;

class BridgeException implements Exception {
  const BridgeException(this.message, {this.canceled = false});

  final String message;
  final bool canceled;

  @override
  String toString() => message;
}

class Bridge {
  Process? _process;
  Completer<Json>? _pending;
  void Function(Json)? _progress;
  int _id = 0;
  bool _disposed = false;
  bool _cancelRequested = false;

  Future<Json> call(
    String method, {
    Json arguments = const {},
    void Function(Json)? onProgress,
  }) async {
    if (_disposed || _pending != null) {
      throw StateError('Go-ядро недоступно для новой операции');
    }

    final pending = Completer<Json>();
    _pending = pending;
    _progress = onProgress;
    final id = ++_id;
    try {
      final process = _process ?? await _start();
      process.stdin.writeln(
        jsonEncode({'id': id, 'method': method, ...arguments}),
      );
      if (_cancelRequested) cancel();
    } catch (error, stack) {
      pending.completeError(error, stack);
    }
    try {
      return await pending.future;
    } finally {
      _pending = null;
      _progress = null;
      _cancelRequested = false;
    }
  }

  Future<Process> _start() async {
    final executable =
        Platform.environment['LOGFINDER_BRIDGE'] ??
        '${File(Platform.resolvedExecutable).parent.path}/logfinder-bridge';
    final process = await Process.start(executable, []);
    if (_disposed) {
      process.kill();
      throw const BridgeException('Приложение закрывается');
    }
    _process = process;
    String? diagnostic;
    process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen(
          (line) => diagnostic = line,
          onError: (Object error) {
            diagnostic = error.toString();
          },
        );
    unawaited(_read(process));
    unawaited(
      process.stdin.done.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) => _fail(process, error),
      ),
    );
    unawaited(
      process.exitCode.then((code) {
        _fail(
          process,
          BridgeException(
            'Go-ядро завершилось (код $code)${diagnostic == null ? '' : ': $diagnostic'}',
          ),
        );
      }),
    );
    return process;
  }

  Future<void> _read(Process process) async {
    try {
      await for (final line
          in process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        final event = line.length > 65536
            ? await Isolate.run(() => _decode(line))
            : _decode(line);
        if (_process != process || event['id'] != _id) continue;
        final progress = event['progress'];
        if (progress is Json) {
          _progress?.call(progress.values.single as Json);
          continue;
        }
        final pending = _pending;
        if (pending == null || pending.isCompleted) continue;
        final error = event['error'];
        if (error is String) {
          pending.completeError(
            BridgeException(error, canceled: event['canceled'] == true),
          );
        } else {
          final result = event['result'] as Json?;
          pending.complete(result?.values.firstOrNull as Json? ?? {});
        }
      }
    } catch (error) {
      _fail(process, error);
    }
  }

  static Json _decode(String line) => jsonDecode(line) as Json;

  void _fail(Process process, Object error) {
    if (_process != process) return;
    _process = null;
    process.kill();
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.completeError(error);
  }

  void cancel() {
    if (_pending == null) return;
    _cancelRequested = true;
    final process = _process;
    if (process != null) {
      process.stdin.writeln(jsonEncode({'id': _id, 'method': 'cancel'}));
    }
  }

  void dispose() {
    _disposed = true;
    final process = _process;
    if (process != null) {
      cancel();
      unawaited(
        process.stdin.close().then<void>(
          (_) {},
          onError: (Object error) {
            _fail(process, error);
          },
        ),
      );
    }
  }
}

class LogEntry {
  LogEntry(Json json)
    : time = json['time'] as String,
      level = json['level'] as String,
      file = json['file'] as String,
      message = json['message'] as String,
      raw = json['raw'] as String;

  final String time;
  final String level;
  final String file;
  final String message;
  final String raw;
}

class LogPage {
  LogPage(Json json)
    : entries = (json['Entries'] as List<Object?>? ?? [])
          .map((entry) => LogEntry(entry as Json))
          .toList(),
      records = (json['Records'] as List<Object?>? ?? []).cast<int>(),
      offset = json['Offset'] as int,
      next = json['Next'] as int,
      total = json['Total'] as int,
      done = json['Done'] as bool;

  LogPage.loaded({
    required this.entries,
    required this.records,
    required this.offset,
    required this.next,
    required this.total,
    required this.done,
  });

  LogPage.append(LogPage previous, LogPage nextPage)
    : entries = [...previous.entries, ...nextPage.entries],
      records = [...previous.records, ...nextPage.records],
      offset = previous.offset,
      next = nextPage.next,
      total = nextPage.total,
      done = nextPage.done;

  final List<LogEntry> entries;
  final List<int> records;
  final int offset;
  final int next;
  final int total;
  final bool done;
}
