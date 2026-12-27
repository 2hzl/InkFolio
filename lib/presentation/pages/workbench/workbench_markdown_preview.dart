import 'package:flutter/material.dart';
import 'code_ide_panels.dart';

/// 纯 Flutter 深色 Darcula 风格轻量 Markdown 实时预览面板（零新增依赖）
class WorkbenchMarkdownPreview extends StatelessWidget {
  final String markdown;

  const WorkbenchMarkdownPreview({super.key, required this.markdown});

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(markdown);
    return Container(
      width: double.infinity,
      color: IdeaPalette.frameBg,
      child: SelectionArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (blocks.isEmpty)
                const Text(
                  '暂无 Markdown 内容，在左侧编辑区输入即可实时预览。',
                  style: TextStyle(color: IdeaPalette.textMuted, fontSize: 12.5),
                ),
              for (final b in blocks) ...[
                _renderBlock(b),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<_MdBlock> _parseBlocks(String src) {
    final lines = src.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
    final out = <_MdBlock>[];
    var inCode = false;
    final codeBuf = StringBuffer();
    String codeLang = '';

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('```')) {
        if (!inCode) {
          inCode = true;
          codeLang = trimmed.substring(3).trim();
          codeBuf.clear();
        } else {
          inCode = false;
          out.add(_MdBlock(_MdKind.code, codeBuf.toString().trimRight(), meta: codeLang));
        }
        continue;
      }
      if (inCode) {
        codeBuf.writeln(line);
        continue;
      }
      if (trimmed.isEmpty) continue;
      if (RegExp(r'^-{3,}$|^\*{3,}$').hasMatch(trimmed)) {
        out.add(const _MdBlock(_MdKind.hr, ''));
      } else if (trimmed.startsWith('### ')) {
        out.add(_MdBlock(_MdKind.h3, trimmed.substring(4)));
      } else if (trimmed.startsWith('## ')) {
        out.add(_MdBlock(_MdKind.h2, trimmed.substring(3)));
      } else if (trimmed.startsWith('# ')) {
        out.add(_MdBlock(_MdKind.h1, trimmed.substring(2)));
      } else if (trimmed.startsWith('> ')) {
        out.add(_MdBlock(_MdKind.quote, trimmed.substring(2)));
      } else if (trimmed.startsWith('- ') || trimmed.startsWith('* ')) {
        out.add(_MdBlock(_MdKind.bullet, trimmed.substring(2)));
      } else {
        out.add(_MdBlock(_MdKind.paragraph, trimmed));
      }
    }
    if (inCode && codeBuf.isNotEmpty) {
      out.add(_MdBlock(_MdKind.code, codeBuf.toString().trimRight(), meta: codeLang));
    }
    return out;
  }

  Widget _renderBlock(_MdBlock b) {
    switch (b.kind) {
      case _MdKind.h1:
        return Container(
          padding: const EdgeInsets.only(bottom: 4),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: IdeaPalette.border, width: 1)),
          ),
          child: _inlineText(
            b.text,
            const TextStyle(color: IdeaPalette.textPrimary, fontSize: 19, fontWeight: FontWeight.w800, height: 1.35),
          ),
        );
      case _MdKind.h2:
        return _inlineText(
          b.text,
          const TextStyle(color: IdeaPalette.textPrimary, fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.35),
        );
      case _MdKind.h3:
        return _inlineText(
          b.text,
          const TextStyle(color: Color(0xFF9AC0FF), fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.35),
        );
      case _MdKind.hr:
        return const Divider(color: IdeaPalette.border, height: 12);
      case _MdKind.quote:
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: IdeaPalette.panelBg.withOpacity(0.6),
            border: const Border(left: BorderSide(color: IdeaPalette.accentBlue, width: 3)),
          ),
          child: _inlineText(
            b.text,
            const TextStyle(color: IdeaPalette.textMuted, fontSize: 12.5, height: 1.5, fontStyle: FontStyle.italic),
          ),
        );
      case _MdKind.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 2, right: 6),
              child: Text('•', style: TextStyle(color: IdeaPalette.accentBlue, fontSize: 13, fontWeight: FontWeight.bold)),
            ),
            Expanded(
              child: _inlineText(
                b.text,
                const TextStyle(color: IdeaPalette.textPrimary, fontSize: 13, height: 1.5),
              ),
            ),
          ],
        );
      case _MdKind.code:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: IdeaPalette.panelBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: IdeaPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (b.meta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(b.meta, style: const TextStyle(color: IdeaPalette.textMuted, fontSize: 10)),
                ),
              Text(
                b.text,
                style: const TextStyle(color: Color(0xFF6AAB73), fontFamily: 'monospace', fontSize: 12, height: 1.45),
              ),
            ],
          ),
        );
      case _MdKind.paragraph:
        return _inlineText(
          b.text,
          const TextStyle(color: IdeaPalette.textPrimary, fontSize: 13, height: 1.55),
        );
    }
  }

  Widget _inlineText(String text, TextStyle base) {
    final pattern = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`)');
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: base));
      }
      final tok = m.group(0)!;
      if (tok.startsWith('**')) {
        spans.add(TextSpan(
          text: tok.substring(2, tok.length - 2),
          style: base.copyWith(fontWeight: FontWeight.w700, color: Colors.white),
        ));
      } else {
        spans.add(TextSpan(
          text: tok.substring(1, tok.length - 1),
          style: base.copyWith(
            fontFamily: 'monospace',
            fontSize: (base.fontSize ?? 13) - 1,
            color: const Color(0xFF4EC9B0),
            backgroundColor: IdeaPalette.panelBg,
          ),
        ));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: base));
    }
    return Text.rich(TextSpan(children: spans, style: base));
  }
}

enum _MdKind { h1, h2, h3, quote, bullet, code, hr, paragraph }

class _MdBlock {
  final _MdKind kind;
  final String text;
  final String meta;

  const _MdBlock(this.kind, this.text, {this.meta = ''});
}
