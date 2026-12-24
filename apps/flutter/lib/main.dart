import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'bridge.dart';
import 'config.dart';
import 'selection_surface.dart';
import 'connection_loading.dart';
import 'connection_vault.dart';
import 'log_minimap.dart';

const _background = Color(0xff242629);
const _panel = Color(0xff2b2e32);
const _surface = Color(0xff35393e);
const _line = Color(0xff454a50);
const _text = Color(0xffe6e8eb);
const _muted = Color(0xffa5aab1);
const _accent = Color(0xffe1e3e5);
const _error = Color(0xfffb4934);
const _headerSurface = Color(0xff272a2e);
const _sidebarPanel = Color(0xff292c30);
const _inputSurface = Color(0xff303438);
const _cardSurface = Color(0xff2f3337);
final _macOS = defaultTargetPlatform == TargetPlatform.macOS;
const _windowChannel = MethodChannel('logfinder/window');
const _softShadow = [
  BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 3)),
];
const _mono = 'Menlo';
const _levels = [
  'TRACE',
  'DEBUG',
  'INFO',
  'NOTICE',
  'WARN',
  'ERROR',
  'CRIT',
  'FATAL',
  'PANIC',
  'OTHER',
];

void main() => runApp(const LogFinderApp());

class LogFinderApp extends StatelessWidget {
  const LogFinderApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Epilogue',
    debugShowCheckedModeBanner: false,
    scrollBehavior: const _GutterScrollBehavior(),
    theme: ThemeData(
      brightness: Brightness.dark,
      splashFactory: NoSplash.splashFactory,
      hoverColor: const Color(0x12e1e3e5),
      highlightColor: Colors.transparent,
      focusColor: _accent.withValues(alpha: .12),
      dialogTheme: DialogThemeData(
        elevation: 8,
        shadowColor: const Color(0x33000000),
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: _panel,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: _line.withValues(alpha: .7)),
        ),
        contentTextStyle: const TextStyle(color: _text, fontSize: 12),
        actionTextColor: _accent,
      ),
      colorScheme: const ColorScheme.dark(
        primary: _accent,
        onPrimary: _background,
        secondary: Color(0xffd5d7da),
        onSecondary: _background,
        secondaryContainer: _surface,
        onSecondaryContainer: _text,
        primaryContainer: _surface,
        onPrimaryContainer: _text,
        tertiary: Color(0xffd3869b),
        surface: _panel,
        surfaceContainerHighest: _surface,
        surfaceContainerLow: _sidebarPanel,
        surfaceContainerHigh: _inputSurface,
        onSurface: _text,
        error: _error,
        outline: _line,
      ),
      scaffoldBackgroundColor: _background,
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(5),
        radius: const Radius.circular(4),
        crossAxisMargin: 3,
        mainAxisMargin: 12,
        thumbColor: WidgetStatePropertyAll(_muted.withValues(alpha: .4)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: _panel,
        elevation: 10,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        menuPadding: const EdgeInsets.all(6),
        labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12)),
      ),
      dividerColor: _line.withValues(alpha: .28),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: _inputSurface,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.transparent),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 1,
          shadowColor: const Color(0x22000000),
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: _text,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
    home: const LogWorkspace(),
  );
}

class _GutterScrollBehavior extends MaterialScrollBehavior {
  const _GutterScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => Scrollbar(
    controller: details.controller,
    child: Padding(
      padding: axisDirectionToAxis(details.direction) == Axis.vertical
          ? const EdgeInsets.only(right: 12)
          : const EdgeInsets.only(bottom: 12),
      child: child,
    ),
  );
}

Widget _tile(Widget child, {EdgeInsets margin = EdgeInsets.zero}) => Container(
  margin: margin,
  clipBehavior: Clip.antiAlias,
  decoration: BoxDecoration(
    color: _panel,
    boxShadow: _softShadow,
    border: Border.all(color: const Color(0x08ffffff)),
    borderRadius: BorderRadius.circular(18),
  ),
  child: child,
);

String _basename(String path) => path.split('/').last;

int _textBoundary(String text, int offset) {
  if (offset >= text.length) return text.length;
  final unit = text.codeUnitAt(offset);
  return unit >= 0xdc00 && unit <= 0xdfff ? offset - 1 : offset;
}

String _logMessage(LogEntry entry) {
  var text = entry.message.isEmpty ? entry.raw : entry.message;
  final timestamp = '[${entry.time}]';
  if (entry.time.isNotEmpty && text.startsWith(timestamp)) {
    text = text.substring(timestamp.length).trimLeft();
    final level = '[${entry.level}]';
    if (text.startsWith(level)) text = text.substring(level.length).trimLeft();
  }
  return text;
}

String _preview(String text) => text.length <= 512
    ? text
    : '${text.substring(0, _textBoundary(text, 512))}…';

String _bytes(int size) {
  if (size >= 1024 * 1024) {
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} МиБ';
  }
  if (size >= 1024) return '${(size / 1024).toStringAsFixed(1)} КиБ';
  return '$size Б';
}

class LogWorkspace extends StatefulWidget {
  const LogWorkspace({super.key});

  @override
  State<LogWorkspace> createState() => _LogWorkspaceState();
}

class _LogWorkspaceState extends State<LogWorkspace> {
  final _bridge = Bridge();
  final _textFilter = TextEditingController();
  final _pathFilter = TextEditingController();
  final _searchFocus = FocusNode();
  final _listScroll = ScrollController();

  bool _home = true;
  String _connectionSearch = '';
  String _connectionGroup = 'all';
  final List<SourceSelection> _connections = [];
  final _vault = ConnectionVault();
  bool _vaultAvailable = false;
  SourceConfig _config = const SourceConfig();
  List<String> _files = [];
  List<String> _visibleFiles = [];
  LogPage? _page;
  LogEntry? _selected;
  String? _document;
  String? _snapshotWarning;
  String? _notice;
  String? _operation;
  Json? _progress;
  String _level = '';
  String _fileFilter = '';
  String _pageMethod = 'snapshot';
  Json _appliedQuery = const {};
  bool _caseSensitive = false;
  bool _byTime = true;
  bool _descending = false;
  bool _wrapLogs = false;
  bool _compactLogs = true;
  bool _raw = true;
  bool _sidebarVisible = true;
  double _sidebarWidth = 224;
  bool _resizingSidebar = false;
  bool _advancedFilters = false;
  int _detailPart = 0;
  bool _canceling = false;
  bool _indexCached = false;
  bool _failed = false;
  int _snapshotCount = 0;
  bool _minimapVisible = true;
  bool _connectionLoading = false;
  String _loadingTarget = '';
  int _connectionStep = 0;
  Completer<void>? _loadingCompletion;
  bool _hasSnapshot = false;

  bool get _busy => _operation != null;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreConnections());
  }

  Future<void> _restoreConnections() =>
      _execute('Загрузка подключений', () async {
        final saved = await _vault.read();
        if (!mounted) return;
        setState(() {
          _connections
            ..clear()
            ..addAll(saved.connections);
          _trustedHostKeys
            ..clear()
            ..addAll(saved.trustedHostKeys);
          _vaultAvailable = true;
        });
      });

  Future<void> _rememberConnection(
    SourceSelection selection, {
    SourceConfig? replacing,
  }) async {
    if (!_vaultAvailable) throw StateError('Защищённое хранилище недоступно');
    final config = selection.config;
    final updated =
        _connections
            .where(
              (item) =>
                  !identical(item.config, replacing) &&
                  !(item.config.remote == config.remote &&
                      item.config.host == config.host &&
                      item.config.port == config.port &&
                      item.config.user == config.user &&
                      item.config.root == config.root &&
                      item.openFile == selection.openFile),
            )
            .toList()
          ..insert(0, selection);
    await _vault.write(updated, _trustedHostKeys);
    if (!mounted) return;
    setState(
      () => _connections
        ..clear()
        ..addAll(updated),
    );
  }

  Future<void> _removeConnection(SourceSelection selection) => _execute(
    'Удаление подключения',
    () async {
      final updated = _connections.where((item) => item != selection).toList();
      final trusted = Map<String, String>.of(_trustedHostKeys);
      final config = selection.config;
      if (config.remote &&
          !updated.any(
            (item) =>
                item.config.remote &&
                item.config.host == config.host &&
                item.config.port == config.port,
          )) {
        trusted.remove('${config.host}:${config.port}');
      }
      await _vault.write(updated, trusted);
      if (!mounted) return;
      setState(() {
        _connections
          ..clear()
          ..addAll(updated);
        _trustedHostKeys
          ..clear()
          ..addAll(trusted);
      });
    },
  );

  @override
  void dispose() {
    _completeLoadingAnimation();
    _bridge.dispose();
    _textFilter.dispose();
    _pathFilter.dispose();
    _searchFocus.dispose();
    _listScroll.dispose();
    super.dispose();
  }

  Future<void> _execute(String title, Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _operation = title;
      _notice = null;
      _failed = false;
    });
    try {
      await work();
      if (mounted && _connectionLoading && !_canceling) {
        final completion = Completer<void>();
        _loadingCompletion = completion;
        setState(() => _connectionStep = 3);
        await completion.future;
        _loadingCompletion = null;
      }
    } catch (error) {
      if (!mounted) return;
      final canceled = error is BridgeException && error.canceled;
      setState(() {
        _notice = canceled ? 'Операция отменена' : error.toString();
        _failed = !canceled;
      });
    } finally {
      if (mounted) {
        setState(() {
          _operation = null;
          _connectionLoading = false;
          _progress = null;
          _canceling = false;
        });
      }
    }
  }

  final Map<String, String> _trustedHostKeys = {};

  void _completeLoadingAnimation() {
    final completion = _loadingCompletion;
    if (completion != null && !completion.isCompleted) completion.complete();
  }

  void _handleProgress(Json progress) {
    if (!mounted || _canceling) return;
    setState(() {
      _progress = progress;
      if (!_connectionLoading) return;
      final stage = progress['Stage'] as String?;
      if (stage != null) {
        _connectionStep = switch (stage) {
          'connecting' => 0,
          'reading' => 1,
          'preparing' => 2,
          _ => throw StateError('Неизвестный этап подключения'),
        };
      } else if (_connectionStep < 2) {
        _connectionStep = 1;
      }
    });
  }

  Future<Json> _request(String method, [Json arguments = const {}]) async {
    final target = arguments['target'] as Json?;
    final endpoint = target == null
        ? ''
        : '${target['host']}:${target['port']}';
    final trusted = _trustedHostKeys[endpoint];
    final request = <String, Object?>{
      ...arguments,
      if (target != null) 'target': {...target, 'trustedHostKey': ?trusted},
    };
    try {
      return await _bridge.call(
        method,
        arguments: request,
        onProgress: _handleProgress,
      );
    } on BridgeException catch (error) {
      final match = RegExp(
        r'LOGFINDER_UNKNOWN_HOST_KEY=(SHA256:[A-Za-z0-9+/]+)',
      ).firstMatch(error.message);
      if (match == null || target == null || !mounted || _canceling) rethrow;
      final fingerprint = match.group(1)!;
      final accepted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Новый SSH-сервер'),
          content: SizedBox(
            width: 520,
            child: SelectableText(
              'Сервер $endpoint ещё не известен. Сверьте отпечаток ключа с администратором:\n\n$fingerprint\n\nПодтверждённый ключ будет сохранён в Keychain.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Доверять и подключиться'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted || _canceling) {
        throw const BridgeException('Подключение отменено', canceled: true);
      }
      final trustedKeys = {..._trustedHostKeys, endpoint: fingerprint};
      await _vault.write(_connections, trustedKeys);
      _trustedHostKeys
        ..clear()
        ..addAll(trustedKeys);
      return _bridge.call(
        method,
        arguments: {
          ...arguments,
          'target': {...target, 'trustedHostKey': fingerprint},
        },
        onProgress: _handleProgress,
      );
    }
  }

  Future<void> _configure({SourceConfig? initial}) async {
    if (_busy) return;
    if (!_vaultAvailable) await _restoreConnections();
    if (!mounted || !_vaultAvailable) return;
    final selection = await showDialog<SourceSelection>(
      context: context,
      builder: (context) => SourceDialog(initial: initial ?? _config),
    );
    if (!mounted || selection == null) return;
    final config = selection.config;
    var saved = false;
    await _execute('Сохранение подключения', () async {
      await _rememberConnection(selection, replacing: initial);
      saved = true;
    });
    if (!mounted || !saved) return;
    if (selection.openFile) {
      await _open(config.root, source: config);
    } else {
      await _scan(config);
    }
  }

  void _startConnectionLoading(SourceConfig config, {String? path}) =>
      setState(() {
        _connectionLoading = true;
        _loadingTarget = config.remote
            ? '${config.user}@${config.host}:${config.port}'
            : path ?? config.root;
        _connectionStep = 0;
      });

  Future<void> _scan(SourceConfig config) => _execute('Сканирование', () async {
    _startConnectionLoading(config);
    if (_document != null) {
      await _request('close');
      if (!mounted) return;
      setState(() {
        _document = null;
        _page = null;
        _selected = null;
      });
    }
    if (!_vaultAvailable) throw StateError('Защищённое хранилище недоступно');
    final result = await _request('scan', {
      'target': config.target,
      'path': config.root,
      'scan': config.limits,
    });
    if (!mounted) return;
    setState(() {
      _home = false;
      _config = config;
      _files = (result['Files'] as List<Object?>? ?? []).cast<String>();
      _updateVisibleFiles(_fileFilter);
      _snapshotWarning = (result['Warning'] as String).isEmpty
          ? null
          : result['Warning'] as String;
      _snapshotCount = result['Count'] as int;
      _connectionStep = 2;
      _hasSnapshot = true;
      _page = null;
      _selected = null;
      _progress = null;
    });
    await _rememberConnection((config: config, openFile: false));
    await _firstPage();
  });

  Future<void> _pickFile() async {
    if (_busy) return;
    if (_config.remote) {
      final path = await showDialog<String>(
        context: context,
        builder: (context) => const _RemotePathDialog(),
      );
      if (mounted && path != null) await _open(path);
      return;
    }
    String? path;
    await _execute(
      'Выбор файла',
      () async => path = await pickPath(directory: false),
    );
    if (mounted && path != null) await _open(path!);
  }

  Future<void> _open(String path, {SourceConfig? source}) =>
      _execute('Индексация файла', () async {
        _startConnectionLoading(source ?? _config, path: path);
        final info = await _request('open', {
          'target': (source ?? _config).target,
          'path': path,
        });
        if (!mounted) return;
        setState(() {
          if (source != null) {
            _config = source;
            _hasSnapshot = false;
            _snapshotWarning = null;
            _files = [];
            _updateVisibleFiles(_fileFilter);
          }
          _home = false;
          _document = (info['File'] as Json)['Path'] as String;
          _indexCached = info['CacheHit'] as bool;
          _connectionStep = 2;
          _selected = null;
          _page = null;
          _progress = null;
        });
        final config = source ?? _config;
        await _rememberConnection((
          config: SourceConfig(
            remote: config.remote,
            root: path,
            host: config.host,
            port: config.port,
            user: config.user,
            password: config.password,
            key: config.key,
            passphrase: config.passphrase,
            limits: config.limits,
          ),
          openFile: true,
        ));
        await _firstPage();
      });

  Future<void> _showSnapshot() => _execute('Загрузка снимка', () async {
    if (_document == null) return;
    await _request('close');
    if (!mounted) return;
    setState(() {
      _document = null;
      _page = null;
      _selected = null;
    });
    if (_hasSnapshot) await _firstPage();
  });

  Json get _query => {
    'text': _textFilter.text,
    'file': _pathFilter.text,
    'level': _level,
    'caseSensitive': _caseSensitive,
  };

  bool get _hasQuery =>
      _textFilter.text.isNotEmpty ||
      _pathFilter.text.isNotEmpty ||
      _level.isNotEmpty;

  Future<void> _firstPage() async {
    final query = _query;
    final method = _document == null
        ? 'snapshot'
        : (_hasQuery ? 'search' : 'page');
    await _loadPage(method, 0, query);
  }

  Future<void> _loadPage(
    String method,
    int offset,
    Json query, {
    bool append = false,
  }) async {
    final allMatches =
        (query['text'] as String).isNotEmpty ||
        (query['file'] as String).isNotEmpty ||
        (query['level'] as String).isNotEmpty;
    final entries = <LogEntry>[];
    final records = <int>[];
    var next = offset;
    const target = 250;
    LogPage page;
    do {
      if (!mounted) return;
      if (_canceling) {
        throw const BridgeException('Операция отменена', canceled: true);
      }
      page = LogPage(
        await _request(method, {
          'offset': next,
          'query': query,
          'byTime': _byTime,
          'descending': _descending,
          'limit': allMatches ? 4096 : (target - entries.length).clamp(1, 4096),
        }),
      );
      entries.addAll(page.entries);
      records.addAll(page.records);
      next = page.next;
      if (!page.done && page.next <= page.offset) {
        throw StateError('Ядро не продвинуло курсор чтения');
      }
    } while (!page.done && (allMatches || entries.length < target));
    if (!mounted) return;
    final loaded = LogPage.loaded(
      entries: entries,
      records: records,
      offset: offset,
      next: page.next,
      total: page.total,
      done: page.done,
    );
    setState(() {
      _pageMethod = method;
      _appliedQuery = query;
      _page = append ? LogPage.append(_page!, loaded) : loaded;
      if (!append) _selected = null;
    });
    if (!append && _listScroll.hasClients) _listScroll.jumpTo(0);
  }

  Future<void> _applyFilters() async {
    if (_document == null && !_hasSnapshot) return;
    await _execute('Поиск записей', _firstPage);
  }

  Future<void> _loadMore() async {
    final page = _page;
    if (page == null || page.done || _busy) return;
    await _execute(
      'Загрузка записей',
      () => _loadPage(_pageMethod, page.next, _appliedQuery, append: true),
    );
  }

  void _updateVisibleFiles(String value) {
    _fileFilter = value;
    final needle = value.toLowerCase();
    _visibleFiles = needle.isEmpty
        ? _files
        : _files.where((file) => file.toLowerCase().contains(needle)).toList();
  }

  void _cancel() {
    setState(() => _canceling = true);
    _bridge.cancel();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
          _searchFocus.requestFocus,
      const SingleActivator(LogicalKeyboardKey.keyO, meta: true): _pickFile,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_busy && !_canceling && _operation != 'Выбор файла') {
          _cancel();
        } else if (_selected != null) {
          setState(() => _selected = null);
        }
      },
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        body: Stack(
          children: [
            SafeArea(
              top: !_macOS,
              child: Column(
                children: [
                  _toolbar(),
                  Expanded(
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: Duration(
                            milliseconds: _resizingSidebar ? 0 : 200,
                          ),
                          curve: Curves.easeOutCubic,
                          width: _sidebarVisible ? _sidebarWidth : 0,
                          clipBehavior: Clip.hardEdge,
                          decoration: const BoxDecoration(),
                          child: OverflowBox(
                            alignment: Alignment.centerLeft,
                            minWidth: _sidebarWidth,
                            maxWidth: _sidebarWidth,
                            child: _tile(
                              _sidebar(),
                              margin: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                            ),
                          ),
                        ),
                        if (_sidebarVisible)
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragStart: (_) =>
                                  setState(() => _resizingSidebar = true),
                              onHorizontalDragEnd: (_) =>
                                  setState(() => _resizingSidebar = false),
                              onHorizontalDragCancel: () =>
                                  setState(() => _resizingSidebar = false),
                              onHorizontalDragUpdate: (event) => setState(() {
                                _sidebarWidth = (_sidebarWidth + event.delta.dx)
                                    .clamp(
                                      180.0,
                                      (MediaQuery.sizeOf(context).width * .45)
                                          .clamp(180.0, 480.0),
                                    );
                              }),
                              child: Tooltip(
                                message: 'Перетащите, чтобы изменить ширину',
                                child: SizedBox(
                                  width: 6,
                                  child: Center(
                                    child: Container(
                                      width: 2,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: _line.withValues(alpha: .5),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_home)
                                _tile(
                                  _heading(),
                                  margin: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    8,
                                  ),
                                ),
                              if (!_home && (_document != null || _hasSnapshot))
                                _filters(),
                              if (_busy && !_connectionLoading) _progressBar(),
                              if (_notice != null)
                                _noticeBar(
                                  _notice!,
                                  error: _failed,
                                  dismiss: () => setState(() => _notice = null),
                                ),
                              if (_document == null && _snapshotWarning != null)
                                _noticeBar(
                                  'Неполный снимок: ${_snapshotWarning!.split('\n').first}',
                                  details: _snapshotWarning,
                                  error: true,
                                  dismiss: () =>
                                      setState(() => _snapshotWarning = null),
                                ),
                              Expanded(
                                child: _home
                                    ? _connectionsView()
                                    : _tile(
                                        _records(),
                                        margin: const EdgeInsets.fromLTRB(
                                          12,
                                          0,
                                          12,
                                          8,
                                        ),
                                      ),
                              ),
                              AnimatedSize(
                                duration: const Duration(milliseconds: 200),
                                curve: Curves.easeOutCubic,
                                alignment: Alignment.bottomCenter,
                                child: !_home && _selected != null
                                    ? SizedBox(
                                        height: 220,
                                        child: _tile(
                                          _details(_selected!),
                                          margin: const EdgeInsets.fromLTRB(
                                            12,
                                            0,
                                            12,
                                            8,
                                          ),
                                        ),
                                      )
                                    : const SizedBox(width: double.infinity),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_connectionLoading,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeOutCubic,
                  child: _connectionLoading
                      ? ConnectionLoading(
                          key: const ValueKey('connection'),
                          target: _loadingTarget,
                          step: _connectionStep,
                          progress: _progress,
                          canceling: _canceling,
                          onCancel: _cancel,
                          onFinished: _completeLoadingAnimation,
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _toolbar() => GestureDetector(
    onPanStart: _macOS
        ? (_) => _windowChannel.invokeMethod<void>('drag')
        : null,
    child: Container(
      height: 52,
      padding: EdgeInsets.only(
        left: _macOS ? 88 : 12,
        right: 12,
        top: 8,
        bottom: 8,
      ),
      decoration: const BoxDecoration(color: _headerSurface),
      child: Row(
        children: [
          Tooltip(
            message: _sidebarVisible
                ? 'Скрыть боковую панель'
                : 'Панель скрыта · показать',
            child: SelectionSurface(
              selected: !_sidebarVisible,
              onTap: () => setState(() => _sidebarVisible = !_sidebarVisible),
              child: SizedBox(
                width: 32,
                height: 32,
                child: Center(
                  child: Icon(
                    _sidebarVisible
                        ? Icons.menu_open_rounded
                        : Icons.menu_rounded,
                    size: 18,
                    color: _sidebarVisible ? _muted : _accent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          const Text(
            'Epilogue',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 22),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final hasLogs = _hasSnapshot || _document != null;
                final width = constraints.maxWidth.clamp(
                  0.0,
                  hasLogs ? 380.0 : 160.0,
                );

                return TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: _home ? 0 : 1),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  builder: (context, fraction, child) {
                    const gap = 6.0;
                    final available = hasLogs ? width - gap : width;
                    final first = hasLogs
                        ? available * (.55 - .10 * fraction)
                        : width;
                    return Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox(
                        width: width,
                        height: 34,
                        child: Stack(
                          children: [
                            Positioned(
                              left: hasLogs ? (first + gap) * fraction : 0,
                              top: 0,
                              bottom: 0,
                              width: hasLogs ? available * .55 : width,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _surface,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: _softShadow,
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                SizedBox(
                                  width: first,
                                  height: 34,
                                  child: _workspaceTab(
                                    'Подключения',
                                    LucideIcons.folderOpen,
                                    _home,
                                    () => setState(() => _home = true),
                                  ),
                                ),
                                if (hasLogs) const SizedBox(width: gap),
                                if (hasLogs)
                                  Expanded(
                                    child: _workspaceTab(
                                      _document == null
                                          ? _config.label
                                          : _basename(_document!),
                                      LucideIcons.terminal,
                                      !_home,
                                      () => setState(() => _home = false),
                                      onClose: _closeTab,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SizedBox(
            width: 40,
            child: _home
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Открыть файл',
                    onPressed: _busy ? null : _pickFile,
                    icon: const Icon(LucideIcons.fileInput, size: 17),
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: EdgeInsets.zero,
                  ),
          ),
        ],
      ),
    ),
  );

  Widget _workspaceTab(
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap, {
    VoidCallback? onClose,
  }) => Tooltip(
    message: label,
    child: SelectionSurface(
      onTap: _busy ? null : onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: selected ? 1 : 0),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        builder: (context, emphasis, child) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Color.lerp(_muted, _text, emphasis)),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: Color.lerp(_muted, _text, emphasis),
                  ),
                ),
              ),
              if (onClose != null) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Закрыть вкладку',
                  onPressed: _busy ? null : onClose,
                  icon: const Icon(Icons.close_rounded, size: 14),
                  constraints: const BoxConstraints.tightFor(
                    width: 24,
                    height: 24,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    foregroundColor: _muted,
                    backgroundColor: _inputSurface,
                    hoverColor: _surface,
                    shape: const CircleBorder(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _closeTab() => _execute('Закрытие вкладки', () async {
    await _request('disconnect');
    if (!mounted) return;
    setState(() {
      _home = true;
      _hasSnapshot = false;
      _document = null;
      _page = null;
      _selected = null;
      _snapshotWarning = null;
      _snapshotCount = 0;
      _files = [];
      _updateVisibleFiles('');
      _config = const SourceConfig();
      _textFilter.clear();
      _pathFilter.clear();
      _level = '';
      _caseSensitive = false;
    });
  });

  Future<void> _launchConnection(SourceSelection selection) async {
    if (selection.openFile) {
      await _open(selection.config.root, source: selection.config);
    } else {
      await _scan(selection.config);
    }
  }

  Widget _connectionsSidebar() {
    const rowHeight = 40.0;
    const rowGap = 4.0;
    const groups = [
      ('all', 'Подключения', Icons.dns_rounded),
      ('sftp', 'SSH / SFTP', LucideIcons.terminal),
      ('local', 'Локальные', LucideIcons.folder),
    ];
    final selected = groups.indexWhere((group) => group.$1 == _connectionGroup);
    return ColoredBox(
      color: _sidebarPanel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              top: selected * (rowHeight + rowGap),
              left: 0,
              right: 0,
              height: rowHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _surface,
                  boxShadow: _softShadow,
                  border: Border.all(color: const Color(0x12ffffff)),
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            Column(
              children: [
                for (final (group, title, icon) in groups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: rowGap),
                    child: SizedBox(
                      height: rowHeight,
                      child: SelectionSurface(
                        onTap: () => setState(() => _connectionGroup = group),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              Icon(icon, size: 16, color: _muted),
                              const SizedBox(width: 10),
                              Text(title, style: const TextStyle(fontSize: 11)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _connectionsView() {
    final needle = _connectionSearch.toLowerCase();
    final connections = _connections.where((item) {
      final config = item.config;
      final groupMatches =
          _connectionGroup == 'all' ||
          (_connectionGroup == 'sftp' ? config.remote : !config.remote);
      return groupMatches &&
          '${config.label} ${config.root}'.toLowerCase().contains(needle);
    }).toList();
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: TextField(
              onChanged: (value) => setState(() => _connectionSearch = value),
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                hintText: 'Найти хост или каталог…',
                prefixIcon: Icon(LucideIcons.search, size: 16),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _MorphMenu(
                enabled: !_busy,
                items: const [
                  ('ssh', Icons.dns_rounded, 'SSH / SFTP'),
                  ('local', LucideIcons.folder, 'Локальный каталог'),
                  ('file', LucideIcons.fileText, 'Локальный файл'),
                ],
                onSelected: (kind) {
                  if (kind == 'file') {
                    _openLocalFile();
                  } else {
                    _configure(initial: SourceConfig(remote: kind == 'ssh'));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: connections.isEmpty
                ? Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _connections.isEmpty
                            ? 'Добавьте сервер или локальный источник через «Добавить».'
                            : 'Нет совпадений',
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ),
                  )
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      ),
                      child: child,
                    ),
                    child: GridView.builder(
                      key: ValueKey(
                        '${_connectionGroup}_${needle}_${connections.length}',
                      ),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 320,
                            mainAxisExtent: 68,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                          ),
                      itemCount: connections.length,
                      itemBuilder: (context, index) =>
                          _connectionCard(connections[index]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openLocalFile() async {
    if (_busy) return;
    if (!_vaultAvailable) await _restoreConnections();
    if (!mounted || !_vaultAvailable) return;
    String? path;
    await _execute(
      'Выбор файла',
      () async => path = await pickPath(directory: false),
    );
    if (mounted && path != null) {
      await _open(path!, source: const SourceConfig());
    }
  }

  Widget _connectionCard(SourceSelection selection) {
    final config = selection.config;
    return _hostCard(
      icon: config.remote ? Icons.dns_rounded : LucideIcons.folder,
      title: config.remote ? config.host : _basename(config.root),
      subtitle: config.remote
          ? '${config.user} · порт ${config.port}'
          : 'Локальный источник',
      caption: config.root,
      onTap: _busy ? null : () => _launchConnection(selection),
      menu: _MorphMenu(
        compact: true,
        icon: LucideIcons.ellipsis,
        label: 'Действия подключения',
        enabled: !_busy,
        items: const [
          ('edit', LucideIcons.pencil, 'Изменить подключение'),
          ('remove', LucideIcons.trash2, 'Убрать из списка'),
        ],
        onSelected: (action) {
          if (action == 'edit') {
            _configure(initial: config);
          } else {
            _removeConnection(selection);
          }
        },
      ),
    );
  }

  Widget _hostCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String caption,
    required VoidCallback? onTap,
    Widget? menu,
  }) => Tooltip(
    message: caption,
    child: SelectionSurface(
      color: _cardSurface,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 18, color: _accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 10),
                  ),
                ],
              ),
            ),
            ?menu,
          ],
        ),
      ),
    ),
  );

  Widget _sidebar() => _home
      ? _connectionsSidebar()
      : ColoredBox(
          color: _sidebarPanel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(
                      _config.remote ? Icons.dns_rounded : LucideIcons.folder,
                      size: 17,
                      color: _accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _config.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Пересканировать каталог',
                      onPressed: _busy || !_hasSnapshot
                          ? null
                          : () => _scan(_config),
                      icon: const Icon(LucideIcons.refreshCw, size: 18),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              if (_hasSnapshot)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                  child: Tooltip(
                    message: _config.root,
                    child: Text(
                      _config.root,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 11),
                    ),
                  ),
                ),
              _fileTile(
                icon: LucideIcons.logs,
                label: 'Снимок каталога',
                subtitle: _hasSnapshot ? '$_snapshotCount записей' : null,
                selected: _document == null && _hasSnapshot,
                onTap: _busy || _document == null ? null : _showSnapshot,
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 20, 16, 9),
                child: Text(
                  'ФАЙЛЫ',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 10,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  onChanged: (value) =>
                      setState(() => _updateVisibleFiles(value)),
                  decoration: const InputDecoration(
                    hintText: 'Фильтр файлов',
                    prefixIcon: Icon(LucideIcons.search, size: 16),
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _visibleFiles.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _files.isEmpty ? 'Нет файлов' : 'Нет совпадений',
                          style: const TextStyle(color: _muted, fontSize: 12),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _visibleFiles.length,
                        itemBuilder: (context, index) {
                          final file = _visibleFiles[index];
                          final slash = file.lastIndexOf('/');
                          return Tooltip(
                            message: file,
                            child: _fileTile(
                              icon: LucideIcons.fileText,
                              label: _basename(file),
                              subtitle: slash > 0
                                  ? file.substring(0, slash)
                                  : null,
                              selected: _document == file,
                              onTap: _busy ? null : () => _open(file),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Text(
                  '${_visibleFiles.length} / ${_files.length} файлов',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              ),
            ],
          ),
        );

  Widget _fileTile({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback? onTap,
    String? subtitle,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    child: SelectionSurface(
      selected: selected,
      onTap: onTap,
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        selected: selected,
        selectedTileColor: Colors.transparent,
        selectedColor: _accent,
        leading: Icon(icon, size: 17, color: selected ? _accent : _muted),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: _muted),
              ),
      ),
    ),
  );

  Widget _heading() {
    final file = _document;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file == null ? 'Обзор логов' : _basename(file),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -.5,
                  ),
                ),
                if (file != null || _hasSnapshot)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Tooltip(
                      message: file ?? _config.root,
                      child: Text(
                        file == null
                            ? _config.root
                            : '$file${_indexCached ? ' · индекс из кэша' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: _muted,
                          fontFamily: _mono,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (file != null) ...[
            IconButton(
              tooltip: 'Переоткрыть файл и обновить индекс',
              onPressed: _busy ? null : () => _open(file),
              icon: const Icon(LucideIcons.refreshCw, size: 18),
            ),
            IconButton(
              tooltip: 'Закрыть файл',
              onPressed: _busy ? null : _showSnapshot,
              icon: const Icon(LucideIcons.x, size: 18),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filters() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _textFilter,
            focusNode: _searchFocus,
            enabled: !_busy,
            style: const TextStyle(fontSize: 13),
            onSubmitted: (_) => _applyFilters(),
            decoration: InputDecoration(
              hintText: 'Найти сообщение, ошибку или запрос…',
              prefixIcon: const Icon(LucideIcons.search, size: 20),
              suffixIcon: IconButton(
                tooltip: 'Найти · Enter',
                onPressed: _busy ? null : _applyFilters,
                icon: const Icon(LucideIcons.arrowRight, size: 18),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (value, label, icon) in [
                ('', 'Все', LucideIcons.layers),
                ('ERROR', 'Ошибки', LucideIcons.circleAlert),
                ('WARN', 'Предупреждения', LucideIcons.triangleAlert),
              ])
                SelectionOption(
                  label: label,
                  icon: icon,
                  selected: _level == value,
                  onTap: _busy
                      ? null
                      : () {
                          setState(() => _level = value);
                          _applyFilters();
                        },
                ),
              SelectionToggle(
                tooltip: 'Дополнительные фильтры',
                selected: _advancedFilters,
                onTap: () =>
                    setState(() => _advancedFilters = !_advancedFilters),
                icon: LucideIcons.slidersHorizontal,
              ),
              if (_document == null)
                _MorphMenu(
                  selectedValue: _byTime
                      ? (_descending ? 'new' : 'old')
                      : 'file',
                  label: _byTime
                      ? (_descending ? 'Сначала новые' : 'Сначала старые')
                      : 'По файлам',
                  icon: LucideIcons.arrowDownWideNarrow,
                  enabled: !_busy,
                  items: const [
                    ('old', LucideIcons.arrowUp, 'Сначала старые'),
                    ('new', LucideIcons.arrowDown, 'Сначала новые'),
                    ('file', LucideIcons.folder, 'По файлам'),
                  ],
                  onSelected: (value) {
                    setState(() {
                      _byTime = value != 'file';
                      _descending = value == 'new';
                    });
                    _applyFilters();
                  },
                ),
              SelectionToggle(
                tooltip: 'Перенос строк',
                selected: _wrapLogs,
                onTap: () => setState(() => _wrapLogs = !_wrapLogs),
                icon: LucideIcons.wrapText,
              ),
              SelectionToggle(
                tooltip: 'Миникарта логов',
                selected: _minimapVisible,
                onTap: () => setState(() => _minimapVisible = !_minimapVisible),
                icon: LucideIcons.panelRight,
              ),
              SelectionToggle(
                tooltip: 'Компактные записи',
                selected: _compactLogs,
                onTap: () => setState(() => _compactLogs = !_compactLogs),
                icon: LucideIcons.list,
              ),
              if (_hasQuery || _caseSensitive)
                TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _textFilter.clear();
                            _pathFilter.clear();
                            _level = '';
                            _caseSensitive = false;
                          });
                          _applyFilters();
                        },
                  icon: const Icon(LucideIcons.x, size: 14),
                  label: const Text('Сбросить'),
                ),
              Text(
                _document == null
                    ? '${_files.length} файлов · $_snapshotCount событий'
                    : 'Полная история',
                style: const TextStyle(color: _muted, fontSize: 11),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: !_advancedFilters
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _panel,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 230,
                            child: TextField(
                              controller: _pathFilter,
                              enabled: !_busy,
                              style: const TextStyle(fontSize: 12),
                              onSubmitted: (_) => _applyFilters(),
                              decoration: const InputDecoration(
                                hintText: 'Часть пути или имя файла',
                                labelText: 'Источник',
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.never,
                                labelStyle: TextStyle(fontSize: 12),
                                hintStyle: TextStyle(fontSize: 12),
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                prefixIcon: Icon(LucideIcons.folder, size: 18),
                              ),
                            ),
                          ),
                          _MorphMenu(
                            selectedValue: _level,
                            label: _level.isEmpty ? 'Все уровни' : _level,
                            icon: LucideIcons.layers,
                            enabled: !_busy,
                            items: [
                              const ('', LucideIcons.layers, 'Все уровни'),
                              for (final level in _levels)
                                (level, LucideIcons.circle, level),
                            ],
                            onSelected: (value) {
                              setState(() => _level = value);
                              _applyFilters();
                            },
                          ),
                          SelectionOption(
                            label: 'Учитывать регистр',
                            icon: LucideIcons.caseSensitive,
                            selected: _caseSensitive,
                            onTap: _busy
                                ? null
                                : () {
                                    setState(
                                      () => _caseSensitive = !_caseSensitive,
                                    );
                                    _applyFilters();
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );

  Widget _progressBar() {
    final progress = _progress;
    final operation = _operation!;
    double? fraction;
    String? detail;
    if (progress != null) {
      final current = progress['Current'] as int?;
      final total = progress['Total'] as int?;
      final bytes = progress['Bytes'] as int?;
      final totalBytes = progress['TotalBytes'] as int?;
      if (bytes != null && totalBytes != null) {
        if (totalBytes > 0) {
          fraction = (bytes / totalBytes).clamp(0, 1).toDouble();
        }
        detail =
            '${_bytes(bytes)} / ${_bytes(totalBytes)} · ${progress['Records']} записей';
      } else if (progress.containsKey('DiscoveryDone')) {
        final discovered = progress['DiscoveryDone'] as bool;
        if (discovered && total != null && total > 0 && current != null) {
          fraction = (current / total).clamp(0, 1).toDouble();
        }
        detail = discovered
            ? '$current / $total файлов'
            : 'Найдено: ${progress['Discovered']}';
        detail +=
            ' · ${progress['Entries']} записей · ${_bytes(progress['BytesRead'] as int)}';
        if ((progress['Failed'] as int) > 0) {
          detail += ' · ошибок: ${progress['Failed']}';
        }
      } else if (total != null && total > 0 && current != null) {
        fraction = (current / total).clamp(0, 1).toDouble();
        detail = 'Проверено $current / $total записей';
      }
    }
    return Column(
      children: [
        LinearProgressIndicator(
          value: _canceling ? null : fraction,
          minHeight: 2,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _canceling ? 'Отмена…' : [operation, ?detail].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted),
                ),
              ),
              if (operation != 'Выбор файла')
                TextButton(
                  onPressed: _canceling ? null : _cancel,
                  child: const Text('Отменить'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _noticeBar(
    String message, {
    String? details,
    required bool error,
    required VoidCallback dismiss,
  }) => ColoredBox(
    color: error ? const Color(0xff3c2927) : _surface,
    child: Padding(
      padding: const EdgeInsets.only(left: 18, right: 6),
      child: Row(
        children: [
          Icon(
            error ? LucideIcons.circleAlert : LucideIcons.info,
            size: 16,
            color: error ? _error : _muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: error ? _error : _muted, fontSize: 12),
            ),
          ),
          if (details != null || error)
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Подробности'),
                  content: SizedBox(
                    width: 620,
                    child: SingleChildScrollView(
                      child: SelectableText(details ?? message),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Закрыть'),
                    ),
                  ],
                ),
              ),
              child: const Text('Подробности'),
            ),
          IconButton(
            onPressed: dismiss,
            tooltip: 'Скрыть',
            icon: const Icon(LucideIcons.x, size: 16),
          ),
        ],
      ),
    ),
  );

  Widget _records() {
    final page = _page;
    if (page == null || page.entries.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.fileSearch, color: _accent, size: 42),
            const SizedBox(height: 12),
            Text(
              page != null
                  ? 'Нет записей'
                  : (_busy ? 'Загрузка логов' : 'Выберите источник логов'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            if (page == null &&
                !_busy &&
                !_hasSnapshot &&
                _document == null) ...[
              const Text(
                'Откройте локальный файл, каталог или подключитесь по SFTP.',
                style: TextStyle(color: _muted),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _configure,
                icon: const Icon(LucideIcons.folderOpen, size: 18),
                label: const Text('Выбрать источник'),
              ),
            ],
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, size) {
        final showFile = _document == null && size.maxWidth >= 620;
        final list = ListView.builder(
          controller: _listScroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          itemCount: page.entries.length + 1,
          itemBuilder: (context, index) {
            if (index == page.entries.length) return _pagination();
            final entry = page.entries[index];
            final record = page.records.isEmpty
                ? page.offset + index
                : page.records[index];
            final active = identical(_selected, entry);
            final date = _entryDate(entry);
            final newDay =
                index == 0 || date != _entryDate(page.entries[index - 1]);
            final time = entry.time.length > 10 && entry.time[4] == '-'
                ? entry.time.substring(11)
                : entry.time;
            final color = _levelColor(entry.level);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (newDay)
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          LucideIcons.calendarDays,
                          size: 13,
                          color: _muted,
                        ),
                        const SizedBox(width: 9),
                        Text(
                          date,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: active ? _surface : _background,
                    boxShadow: _softShadow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: active
                          ? _accent.withValues(alpha: .35)
                          : Colors.transparent,
                    ),
                  ),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      hoverColor: _accent.withValues(alpha: .07),
                      onTap: () => setState(() {
                        _selected = active ? null : entry;
                        _detailPart = 0;
                      }),
                      onDoubleTap: _document == null && !_busy
                          ? () => _open(entry.file)
                          : null,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: _compactLogs ? 8 : 14,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 3,
                              height: 22,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 12),
                            if (size.maxWidth >= 440)
                              SizedBox(
                                width: 100,
                                child: Tooltip(
                                  message:
                                      'Запись ${record + 1} · ${entry.time}',
                                  child: Text(
                                    time.isEmpty ? '—' : time,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: _mono,
                                      fontSize: 11,
                                      color: _muted,
                                    ),
                                  ),
                                ),
                              ),
                            Container(
                              width: 54,
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: .10),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: Text(
                                entry.level,
                                style: TextStyle(
                                  color: color,
                                  fontSize: 10,
                                  fontFamily: _mono,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _preview(_logMessage(entry)),
                                maxLines: _wrapLogs ? null : 1,
                                overflow: _wrapLogs
                                    ? TextOverflow.visible
                                    : TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: _mono,
                                  fontSize: 12,
                                  height: 1.65,
                                  color: _text,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ),
                            if (showFile) ...[
                              const SizedBox(width: 14),
                              Tooltip(
                                message: entry.file,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 180,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _surface,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        LucideIcons.fileText,
                                        size: 12,
                                        color: _muted,
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          _basename(entry.file),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: _muted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
        if (!_minimapVisible || size.maxWidth < 680) return list;
        return Row(
          children: [
            Expanded(child: list),
            LogMinimap(
              entries: page.entries,
              controller: _listScroll,
              levelColor: _levelColor,
            ),
          ],
        );
      },
    );
  }

  String _entryDate(LogEntry entry) =>
      entry.time.length >= 10 && entry.time[4] == '-'
      ? entry.time.substring(0, 10)
      : 'Без даты';

  Color _levelColor(String level) => switch (level) {
    'ERROR' || 'CRIT' || 'FATAL' || 'PANIC' => _error,
    'WARN' => const Color(0xffc5a66b),
    'INFO' => const Color(0xff83a598),
    'NOTICE' => const Color(0xff8ec07c),
    'DEBUG' || 'TRACE' => const Color(0xffd3869b),
    _ => _muted,
  };

  Widget _pagination() {
    final page = _page!;
    return _tile(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _pageMethod == 'search'
                    ? '${page.entries.length} совпадений · проверено ${page.next} из ${page.total}'
                    : 'Показано ${page.entries.length} из ${page.total}',
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
            ),
            if (!page.done)
              TextButton.icon(
                onPressed: _busy ? null : _loadMore,
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(_busy ? 'Загрузка…' : 'Показать ещё'),
              ),
            if (page.done)
              const Icon(LucideIcons.check, size: 16, color: _muted),
          ],
        ),
      ),
      margin: const EdgeInsets.only(top: 8, bottom: 8),
    );
  }

  Widget _details(LogEntry entry) {
    const partSize = 16384;
    final text = _raw ? entry.raw : entry.message;
    final parts = (text.length + partSize - 1) ~/ partSize;
    final start = _textBoundary(text, _detailPart * partSize);
    final end = _textBoundary(text, (_detailPart + 1) * partSize);
    return ColoredBox(
      color: _panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message: entry.file,
                    child: Text(
                      entry.file,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ),
                ),
                if (_document == null)
                  IconButton(
                    tooltip: 'Открыть полную историю',
                    onPressed: _busy ? null : () => _open(entry.file),
                    icon: const Icon(LucideIcons.fileInput, size: 17),
                  ),
                for (final (raw, label, icon) in [
                  (true, 'Оригинал', LucideIcons.fileText),
                  (false, 'Сообщение', LucideIcons.logs),
                ])
                  SelectionOption(
                    label: label,
                    icon: icon,
                    selected: _raw == raw,
                    onTap: () => setState(() {
                      _raw = raw;
                      _detailPart = 0;
                    }),
                  ),
                IconButton(
                  tooltip: 'Копировать',
                  icon: const Icon(LucideIcons.copy, size: 16),
                  onPressed: () => Clipboard.setData(ClipboardData(text: text)),
                ),
                IconButton(
                  tooltip: 'Закрыть запись',
                  icon: const Icon(LucideIcons.x, size: 16),
                  onPressed: () => setState(() => _selected = null),
                ),
              ],
            ),
          ),
          if (parts > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Text(
                    'Фрагмент ${_detailPart + 1} из $parts',
                    style: const TextStyle(color: _muted, fontSize: 11),
                  ),
                  IconButton(
                    tooltip: 'Предыдущий фрагмент',
                    onPressed: _detailPart == 0
                        ? null
                        : () => setState(() => _detailPart--),
                    icon: const Icon(LucideIcons.chevronLeft, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Следующий фрагмент',
                    onPressed: _detailPart + 1 == parts
                        ? null
                        : () => setState(() => _detailPart++),
                    icon: const Icon(LucideIcons.chevronRight, size: 18),
                  ),
                ],
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey((entry, _raw, _detailPart)),
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              child: SelectableText(
                text.substring(start, end),
                style: const TextStyle(
                  fontFamily: _mono,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemotePathDialog extends StatefulWidget {
  const _RemotePathDialog();

  @override
  State<_RemotePathDialog> createState() => _RemotePathDialogState();
}

class _RemotePathDialogState extends State<_RemotePathDialog> {
  final _path = TextEditingController();

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  void _open() {
    final path = _path.text.trim();
    if (path.isNotEmpty) Navigator.pop(context, path);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Открыть файл на сервере'),
    content: SizedBox(
      width: 470,
      child: TextField(
        controller: _path,
        autofocus: true,
        onSubmitted: (_) => _open(),
        decoration: const InputDecoration(labelText: 'Путь на сервере'),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(onPressed: _open, child: const Text('Открыть')),
    ],
  );
}

class _MorphMenu extends StatefulWidget {
  const _MorphMenu({
    required this.items,
    required this.onSelected,
    this.enabled = true,
    this.selectedValue,
    this.compact = false,
    this.label = 'Добавить',
    this.icon = LucideIcons.plus,
  });
  final bool compact;
  final String? selectedValue;
  final String label;
  final IconData icon;
  final List<(String, IconData, String)> items;
  final ValueChanged<String> onSelected;
  final bool enabled;

  @override
  State<_MorphMenu> createState() => _MorphMenuState();
}

class _MorphMenuState extends State<_MorphMenu> {
  bool _open = false;

  Future<void> _show() async {
    final box = context.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _open = true);
    final result = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Закрыть меню',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) =>
          const SizedBox.shrink(),
      transitionBuilder: (routeContext, animation, secondaryAnimation, child) {
        final progress = Curves.easeOutCubic.transform(animation.value);
        final screen = MediaQuery.sizeOf(routeContext);
        final width = screen.width < 264 ? screen.width - 24 : 240.0;
        const rowHeight = 42.0;
        final height = (widget.items.length * rowHeight + 12).clamp(
          0.0,
          screen.height - 24,
        );
        final target = Rect.fromLTWH(
          origin.left.clamp(12.0, screen.width - width - 12),
          origin.top.clamp(12.0, screen.height - height - 12),
          width,
          height,
        );
        final rect = Rect.lerp(origin, target, progress)!;
        return Stack(
          children: [
            Positioned.fromRect(
              rect: rect,
              child: Material(
                color: Color.lerp(_surface, _panel, progress),
                elevation: 4 * progress,
                shadowColor: Colors.black.withValues(alpha: .25),
                borderRadius: BorderRadius.circular(14 + 4 * progress),
                clipBehavior: Clip.antiAlias,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: width,
                  maxWidth: width,
                  minHeight: height,
                  maxHeight: height,
                  child: Opacity(
                    opacity: progress,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          for (final (value, icon, label) in widget.items)
                            SizedBox(
                              height: rowHeight,
                              child: SelectionSurface(
                                selected: widget.selectedValue == value,
                                onTap: () => Navigator.pop(routeContext, value),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(icon, size: 18, color: _muted),
                                      const SizedBox(width: 12),
                                      Text(
                                        label,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: _text,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    setState(() => _open = false);
    if (result != null) widget.onSelected(result);
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: _open ? 0 : 1,
    duration: const Duration(milliseconds: 150),
    child: Tooltip(
      message: widget.label,
      child: SelectionSurface(
        color: _surface,
        onTap: widget.enabled ? _show : null,
        child: widget.compact
            ? SizedBox(
                width: 32,
                height: 32,
                child: Icon(widget.icon, size: 17, color: _muted),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, size: 16),
                    SizedBox(width: 5),
                    Text(widget.label, style: const TextStyle(fontSize: 11)),
                    SizedBox(width: 8),
                    Icon(LucideIcons.chevronDown, size: 14, color: _muted),
                  ],
                ),
              ),
      ),
    ),
  );
}
