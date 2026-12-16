import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../l10n/l10n.dart';
import '../../../state/artifacts.dart' show FilesChannel, filesChannelProvider;
import '../../../ui/chat/render/markdown_body.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../state/desktop_controller.dart';
import '../../account/account_models.dart';
import '../../desktop/task_models.dart';
import '../../desktop/desktop_repository.dart';
import '../../state/tasks_state.dart';
import '../../protocol/wire.dart';

Future<void> openTaskFile(BuildContext context, TaskLocation target, TaskFile file) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _FilePage(
      computer: target.computer,
      name: file.name,
      mime: file.mimeType,
      open: (repository) => repository.openFile(target.id, file.id),
    ),
  ),
);

Future<void> openSessionAttachment(BuildContext context, Computer computer, String sessionId, String id, String name) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            _FilePage(computer: computer, name: name, open: (repository) => repository.openAttachment(sessionId, id)),
      ),
    );

enum _FileKind { pdf, image, markdown, text, external }

class _FilePage extends ConsumerStatefulWidget {
  const _FilePage({required this.computer, required this.name, required this.open, this.mime});

  final Computer computer;
  final String name;
  final String? mime;
  final Future<PocketFileDownload> Function(DesktopRepository) open;

  @override
  ConsumerState<_FilePage> createState() => _FilePageState();
}

class _FilePageState extends ConsumerState<_FilePage> {
  late final FilesChannel _files = ref.read(filesChannelProvider);
  late Future<({File file, _FileKind kind, String mime, String? text})> _ready = _load();
  PocketFileDownload? _download;
  Directory? _folder;
  double? _progress;

  Future<({File file, _FileKind kind, String mime, String? text})> _load() async {
    final desktop = ref.read(desktopControllerProvider(widget.computer).notifier);
    final download = await widget.open(desktop.repository);
    _download = download;
    Directory? folder;
    try {
      final mime = download.mimeType ?? widget.mime ?? 'application/octet-stream';
      final name = download.name.replaceAll(RegExp(r'[/\\\x00-\x1f]'), '_');
      final leaf = name.isEmpty || name == '.' || name == '..' ? 'file' : name;
      final extension = leaf.split('.').last.toLowerCase();
      final kind = switch ((mime, extension)) {
        ('application/pdf', _) || (_, 'pdf') => _FileKind.pdf,
        (final type, _) when type.startsWith('image/') => _FileKind.image,
        (_, 'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' || 'bmp') => _FileKind.image,
        ('text/markdown', _) || (_, 'md' || 'markdown') => _FileKind.markdown,
        (final type, _) when type.startsWith('text/') => _FileKind.text,
        (_, 'txt' || 'json' || 'xml' || 'csv' || 'tsv' || 'log' || 'yaml' || 'yml') ||
        (_, 'html' || 'css' || 'js' || 'ts' || 'py' || 'dart' || 'sql') => _FileKind.text,
        _ => _FileKind.external,
      };
      if ((kind == _FileKind.image || kind == _FileKind.text || kind == _FileKind.markdown) &&
          download.size > PocketFileDownload.memoryLimit) {
        throw const RemoteError('file-too-large');
      }
      if (!mounted) throw const RemoteError('file-closed');
      folder = await (await getTemporaryDirectory()).createTemp('webcross-');
      _folder = folder;
      final file = File('${folder.path}/$leaf');
      final sink = file.openWrite();
      try {
        var received = 0;
        await sink.addStream(
          download.read().map((chunk) {
            received += chunk.length;
            if (mounted) setState(() => _progress = received / download.size);
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
      if (!mounted || await file.length() != download.size) throw const RemoteError('file-incomplete');
      final text = switch (kind) {
        _FileKind.text || _FileKind.markdown => utf8.decode(await file.readAsBytes(), allowMalformed: true),
        _ => null,
      };
      return (file: file, kind: kind, mime: mime, text: text);
    } catch (_) {
      if (folder != null) await _remove(folder);
      rethrow;
    } finally {
      _download = null;
      await download.close();
    }
  }

  Future<void> _remove(Directory folder) async {
    if (_folder == folder) _folder = null;
    try {
      await folder.delete(recursive: true);
    } on FileSystemException {
      // 临时目录可能已被系统清理。
    }
  }

  @override
  void dispose() {
    final folder = _folder;
    final download = _download;
    unawaited(() async {
      await download?.close();
      if (folder != null) await _remove(folder);
    }());
    super.dispose();
  }

  Future<void> _open(File file, String mime) async {
    try {
      await _files.open(file.path, name: file.uri.pathSegments.last, mime: mime, chooser: true);
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.webCrossFileUnavailable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final online = ref.watch(
      desktopControllerProvider(widget.computer).select((state) => state.status == LinkStatus.online),
    );
    return FutureBuilder(
      future: _ready,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final actions = [
          if (data != null)
            GlassIconButton(
              icon: AppIcons.openExternal,
              tooltip: copy.commonOpenWith,
              onPressed: () => _open(data.file, data.mime),
            ),
        ];
        if (data == null) {
          return AppPage.list(
            title: widget.name,
            children: [
              if (snapshot.error case final error?)
                EmptyView(
                  icon: AppIcons.warning,
                  title: _fileError(copy, error),
                  actionLabel:
                      !online ||
                          (error is RemoteError && (error.code == 'file-missing' || error.code == 'file-too-large'))
                      ? null
                      : copy.commonRetry,
                  onAction: () => setState(() {
                    _progress = null;
                    _ready = _load();
                  }),
                )
              else
                Center(child: CircularProgressIndicator(value: _progress)),
            ],
          );
        }
        if (data.kind == _FileKind.pdf || data.kind == _FileKind.image) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.name), actions: actions),
            body: SafeArea(
              child: data.kind == _FileKind.pdf
                  ? _PdfPreview(path: data.file.path, channel: _files)
                  : Center(child: InteractiveViewer(maxScale: 4, child: Image.file(data.file))),
            ),
          );
        }
        return AppPage.list(
          title: widget.name,
          actions: actions,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: switch (data.kind) {
                _FileKind.markdown => MarkdownBody(text: data.text!),
                _FileKind.text => SelectableText(data.text!),
                _ => EmptyView(
                  icon: AppIcons.document,
                  title: widget.name,
                  actionLabel: copy.commonOpenWith,
                  onAction: () => _open(data.file, data.mime),
                ),
              },
            ),
          ],
        );
      },
    );
  }
}

class _PdfPreview extends StatefulWidget {
  const _PdfPreview({required this.path, required this.channel});

  final String path;
  final FilesChannel channel;

  @override
  State<_PdfPreview> createState() => _PdfPreviewState();
}

class _PdfPreviewState extends State<_PdfPreview> {
  late final _info = widget.channel.pdfInfo(widget.path);

  @override
  void dispose() {
    unawaited(widget.channel.pdfClose().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _info,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Text(context.l10n.webCrossFileUnavailable));
      final pages = snapshot.data;
      if (pages == null) return const Center(child: CircularProgressIndicator());
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth - 24).clamp(1.0, 1000.0);
          final pixels = (width * MediaQuery.devicePixelRatioOf(context)).round();
          return InteractiveViewer(
            maxScale: 4,
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: pages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _PdfPage(
                key: ValueKey((index, pixels)),
                aspect: pages[index].width / pages[index].height,
                render: () => widget.channel.pdfPage(widget.path, index, pixels),
              ),
            ),
          );
        },
      );
    },
  );
}

class _PdfPage extends StatefulWidget {
  const _PdfPage({super.key, required this.aspect, required this.render});

  final double aspect;
  final Future<Uint8List> Function() render;

  @override
  State<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends State<_PdfPage> {
  late final _future = widget.render();

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: widget.aspect,
    child: FutureBuilder(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: Text(context.l10n.webCrossFileUnavailable));
        final image = snapshot.data;
        return image == null
            ? const Center(child: CircularProgressIndicator())
            : Image.memory(image, fit: BoxFit.contain);
      },
    ),
  );
}

String _fileError(L10n copy, Object error) => switch (error) {
  RemoteError(code: 'file-missing' || 'source-file-missing') => copy.webCrossFileMissing,
  RemoteError(code: 'file-too-large') => copy.webCrossFileTooLarge,
  _ => copy.webCrossFileUnavailable,
};
