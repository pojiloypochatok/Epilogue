import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'bridge.dart';
import 'selection_surface.dart';

const _picker = MethodChannel('logfinder/picker');

Future<String?> pickPath({required bool directory}) =>
    _picker.invokeMethod<String>('pick', {'directory': directory});

class SourceConfig {
  const SourceConfig({
    this.remote = false,
    this.root = '',
    this.host = '',
    this.port = 22,
    this.user = '',
    this.password = '',
    this.key = '',
    this.passphrase = '',
    this.limits = const {},
  });

  final bool remote;
  final String root;
  final String host;
  final int port;
  final String user;
  final String password;
  final String key;
  final String passphrase;
  final Map<String, int> limits;

  String get label => remote ? '$user@$host:$port' : 'Локальные файлы';

  Json get target => {
    'kind': remote ? 'sftp' : 'local',
    if (remote) ...{
      'host': host,
      'port': port,
      'user': user,
      'password': password,
      'key': key,
      'passphrase': passphrase,
    },
  };
}

typedef SourceSelection = ({SourceConfig config, bool openFile});

class SourceDialog extends StatefulWidget {
  const SourceDialog({required this.initial, super.key});

  final SourceConfig initial;

  @override
  State<SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<SourceDialog> {
  final _form = GlobalKey<FormState>();
  late bool _remote = widget.initial.remote;
  late final _root = TextEditingController(text: widget.initial.root);
  late final _host = TextEditingController(text: widget.initial.host);
  late final _port = TextEditingController(text: '${widget.initial.port}');
  late final _user = TextEditingController(text: widget.initial.user);
  late final _password = TextEditingController(text: widget.initial.password);
  late final _key = TextEditingController(text: widget.initial.key);
  late final _passphrase = TextEditingController(
    text: widget.initial.passphrase,
  );
  static const _mib = 1024 * 1024;
  static const _specs = [
    ('LinesPerFile', 'Записей на файл', 250, 4096, 1),
    ('MaxFiles', 'Макс. файлов (0 — без лимита)', 0, 2147483647, 1),
    ('MaxFileBytes', 'Макс. размер файла, МиБ', 1024, 2147483647, _mib),
    ('MaxResultBytes', 'Бюджет снимка, МиБ', 128, 2147483647, _mib),
    ('IOWorkers', 'Воркеры чтения (0 — авто)', 8, 64, 1),
    ('ParseWorkers', 'Воркеры парсинга (0 — авто)', 0, 64, 1),
  ];
  late final _limits = {
    for (final (id, _, value, _, factor) in _specs)
      id: TextEditingController(
        text: '${(widget.initial.limits[id] ?? value * factor) ~/ factor}',
      ),
  };

  @override
  void dispose() {
    for (final controller in [
      _root,
      _host,
      _port,
      _user,
      _password,
      _key,
      _passphrase,
      ..._limits.values,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(TextEditingController controller, bool directory) async {
    try {
      final path = await pickPath(directory: directory);
      if (mounted && path != null) controller.text = path;
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Не удалось выбрать путь')),
        );
      }
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool secret = false,
    IconData? icon,
    bool? directory,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: .75),
            ),
          ),
        ),
        TextFormField(
          controller: controller,
          obscureText: secret,
          style: const TextStyle(fontSize: 12, height: 1.35),
          autocorrect: false,
          enableSuggestions: !secret,
          decoration: InputDecoration(
            isDense: true,
            hintText: identical(controller, _host)
                ? '192.168.1.10'
                : identical(controller, _user)
                ? 'root'
                : identical(controller, _root)
                ? '/var/log'
                : label,
            hintStyle: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurface
                  .withValues(alpha: .4),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            prefixIcon: icon == null ? null : Icon(icon, size: 16),
            suffixIcon: directory == null
                ? null
                : IconButton(
                    tooltip: 'Выбрать путь',
                    onPressed: () => _pick(controller, directory),
                    icon: const Icon(LucideIcons.folderOpen, size: 18),
                  ),
          ),
          validator:
              validator ??
              (value) => required && (value ?? '').trim().isEmpty
                  ? 'Укажите значение'
                  : null,
        ),
      ],
    ),
  );

  String? Function(String?) _integer(int min, int max) => (value) {
    final number = int.tryParse(value ?? '');
    return number == null || number < min || number > max
        ? 'Диапазон: $min–$max'
        : null;
  };

  void _submit({bool openFile = false}) {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop<SourceSelection>((
      config: SourceConfig(
        remote: _remote,
        root: _root.text.trim(),
        host: _host.text.trim(),
        port: _remote ? int.parse(_port.text) : 22,
        user: _user.text.trim(),
        password: _password.text,
        key: _key.text.trim(),
        passphrase: _passphrase.text,
        limits: {
          for (final (id, _, _, _, factor) in _specs)
            id: int.parse(_limits[id]!.text) * factor,
        },
      ),
      openFile: openFile,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        Icon(_remote ? LucideIcons.terminal : LucideIcons.folder, size: 19),
        const SizedBox(width: 12),
        Text(
          _remote ? 'SSH-подключение' : 'Локальный источник',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ],
    ),
    content: SizedBox(
      width: 520,
      height: MediaQuery.sizeOf(context).height * .62,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(right: 4, top: 4, bottom: 8),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final (remote, label, icon) in [
                    (false, 'Локально', LucideIcons.folder),
                    (true, 'SFTP', LucideIcons.terminal),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: SelectionOption(
                          label: label,
                          icon: icon,
                          selected: _remote == remote,
                          onTap: () => setState(() {
                            if (_remote != remote) _root.clear();
                            _remote = remote;
                          }),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              if (_remote) ...[
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _host,
                        'Хост',
                        required: true,
                        icon: LucideIcons.terminal,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 105,
                      child: _field(
                        _port,
                        'Порт',
                        validator: _integer(1, 65535),
                      ),
                    ),
                  ],
                ),
                _field(
                  _user,
                  'Пользователь',
                  required: true,
                  icon: LucideIcons.userRound,
                ),
                _field(
                  _password,
                  'Пароль SSH',
                  secret: true,
                  icon: LucideIcons.lockKeyhole,
                  validator: (value) =>
                      (value ?? '').isEmpty && _key.text.trim().isEmpty
                      ? 'Укажите пароль или ключ'
                      : null,
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.keyRound, size: 18),
                  title: const Text(
                    'Подключение по SSH-ключу',
                    style: TextStyle(fontSize: 12),
                  ),
                  initiallyExpanded: _key.text.isNotEmpty,
                  maintainState: true,
                  children: [
                    _field(
                      _key,
                      'Приватный ключ SSH',
                      directory: false,
                      icon: LucideIcons.keyRound,
                    ),
                    _field(
                      _passphrase,
                      'Парольная фраза ключа',
                      secret: true,
                      icon: LucideIcons.lockKeyhole,
                    ),
                  ],
                ),
              ],
              _field(
                _root,
                _remote ? 'Каталог или файл на сервере' : 'Каталог или файл',
                directory: _remote ? null : true,
                required: true,
                icon: LucideIcons.folder,
              ),
              ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                childrenPadding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                collapsedShape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                title: const Text(
                  'Лимиты снимка',
                  style: TextStyle(fontSize: 13),
                ),
                leading: const Icon(LucideIcons.slidersHorizontal, size: 18),
                maintainState: true,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) => Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        for (final (id, label, value, max, _) in _specs)
                          SizedBox(
                            width: constraints.maxWidth >= 400
                                ? (constraints.maxWidth - 12) / 2
                                : constraints.maxWidth,
                            child: _field(
                              _limits[id]!,
                              label,
                              validator: _integer(
                                id == 'LinesPerFile' ||
                                        (value > 0 && id.endsWith('Bytes'))
                                    ? 1
                                    : 0,
                                max,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена', style: TextStyle(fontSize: 12)),
      ),
      if (_remote)
        TextButton(
          onPressed: () => _submit(openFile: true),
          child: const Text('Открыть файл', style: TextStyle(fontSize: 12)),
        ),
      FilledButton.icon(
        onPressed: _submit,
        icon: Icon(
          _remote ? LucideIcons.plug : LucideIcons.folderOpen,
          size: 18,
        ),
        label: Text(
          _remote ? 'Подключиться' : 'Открыть каталог',
          style: const TextStyle(fontSize: 12),
        ),
      ),
    ],
  );
}
