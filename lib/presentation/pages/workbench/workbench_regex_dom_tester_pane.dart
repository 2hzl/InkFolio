import 'package:flutter/material.dart';
import '../../../core/engine/sandbox/hiker_dom_bridge.dart';
import 'code_ide_panels.dart';

enum _TesterMode { regex, cssDom, xpath }

/// 代码工作台内置正则 / CSS·Hiker DOM / XPath 提取测试面板
class WorkbenchRegexDomTesterPane extends StatefulWidget {
  final String Function()? readCurrentCode;

  const WorkbenchRegexDomTesterPane({super.key, this.readCurrentCode});

  @override
  State<WorkbenchRegexDomTesterPane> createState() => _WorkbenchRegexDomTesterPaneState();
}

class _WorkbenchRegexDomTesterPaneState extends State<WorkbenchRegexDomTesterPane> {
  final _patternCtrl = TextEditingController();
  final _sampleCtrl = TextEditingController();
  final _domBridge = HikerDomBridge();
  _TesterMode _mode = _TesterMode.regex;
  bool _caseInsensitive = false;
  bool _multiLine = false;
  List<String> _results = const [];
  String? _error;

  @override
  void dispose() {
    _patternCtrl.dispose();
    _sampleCtrl.dispose();
    super.dispose();
  }

  void _runTest() {
    final pattern = _patternCtrl.text;
    final sample = _sampleCtrl.text;
    if (pattern.trim().isEmpty || sample.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }
    try {
      if (_mode == _TesterMode.regex) {
        final re = RegExp(pattern, caseSensitive: !_caseInsensitive, multiLine: _multiLine);
        final matches = re.allMatches(sample).toList();
        final out = <String>[];
        for (var i = 0; i < matches.length; i++) {
          final m = matches[i];
          final buf = StringBuffer('Match #${i + 1}: ${m.group(0) ?? ''}');
          for (var g = 1; g <= m.groupCount; g++) {
            buf.write('  |  Group $g: ${m.group(g) ?? ''}');
          }
          out.add(buf.toString());
        }
        setState(() {
          _results = out;
          _error = null;
        });
      } else {
        final raw = _domBridge.parseDom(
          html: sample,
          selector: pattern.trim(),
          array: true,
          isXpath: _mode == _TesterMode.xpath,
        );
        final list = raw is List
            ? raw.map((e) => '$e').toList()
            : (raw == null ? <String>[] : <String>['$raw']);
        setState(() {
          _results = list;
          _error = null;
        });
      }
    } catch (e) {
      setState(() {
        _results = const [];
        _error = '表达式错误: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint = switch (_mode) {
      _TesterMode.regex => r'正则，如：item-(\d+)',
      _TesterMode.cssDom => 'CSS / Hiker 选择器，如：li&&a&&Text',
      _TesterMode.xpath => 'XPath，如：//a/text()',
    };

    return Container(
      color: IdeaPalette.frameBg,
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _modeChip('RegExp', _TesterMode.regex),
                const SizedBox(width: 4),
                _modeChip('CSS / DOM', _TesterMode.cssDom),
                const SizedBox(width: 4),
                _modeChip('XPath', _TesterMode.xpath),
                if (_mode == _TesterMode.regex) ...[
                  const SizedBox(width: 8),
                  _flagChip('i', _caseInsensitive, () {
                    setState(() => _caseInsensitive = !_caseInsensitive);
                    _runTest();
                  }),
                  const SizedBox(width: 4),
                  _flagChip('m', _multiLine, () {
                    setState(() => _multiLine = !_multiLine);
                    _runTest();
                  }),
                ],
                if (widget.readCurrentCode != null) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      _sampleCtrl.text = widget.readCurrentCode!();
                      _runTest();
                    },
                    child: const Text('载入当前文件', style: TextStyle(color: IdeaPalette.accentBlue, fontSize: 11)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 30,
                  child: TextField(
                    key: const ValueKey('workbench_tester_pattern_input'),
                    controller: _patternCtrl,
                    style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 12, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      hintText: hint,
                      hintStyle: TextStyle(color: IdeaPalette.textMuted.withOpacity(0.65), fontSize: 11),
                      filled: true,
                      fillColor: IdeaPalette.panelBg,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                    ),
                    onChanged: (_) => _runTest(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                height: 30,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: IdeaPalette.accentBlue, padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: _runTest,
                  child: const Text('测试', style: TextStyle(fontSize: 11.5, color: Colors.white)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('workbench_tester_sample_input'),
                    controller: _sampleCtrl,
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(color: IdeaPalette.textPrimary, fontSize: 11.5, fontFamily: 'monospace'),
                    decoration: InputDecoration(
                      hintText: '粘贴样本文本或 HTML 片段...',
                      hintStyle: TextStyle(color: IdeaPalette.textMuted.withOpacity(0.6), fontSize: 11),
                      filled: true,
                      fillColor: IdeaPalette.panelBg.withOpacity(0.45),
                      contentPadding: const EdgeInsets.all(8),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: const BorderSide(color: IdeaPalette.border)),
                    ),
                    onChanged: (_) => _runTest(),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: IdeaPalette.panelBg.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: IdeaPalette.border),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        _error ?? (_results.isEmpty ? '匹配结果将在此实时显示（${_results.length} 项）' : '共匹配 ${_results.length} 项：\n${_results.join('\n')}'),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.45,
                          color: _error != null ? IdeaPalette.errRed : (_results.isEmpty ? IdeaPalette.textMuted : IdeaPalette.runGreen),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip(String label, _TesterMode mode) {
    final active = _mode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: () {
        setState(() => _mode = mode);
        _runTest();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: active ? IdeaPalette.accentBlue.withOpacity(0.22) : IdeaPalette.panelBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: active ? IdeaPalette.accentBlue : IdeaPalette.border),
        ),
        child: Text(
          label,
          style: TextStyle(color: active ? IdeaPalette.accentBlue : IdeaPalette.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _flagChip(String label, bool active, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: active ? IdeaPalette.runGreen.withOpacity(0.2) : IdeaPalette.panelBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: active ? IdeaPalette.runGreen : IdeaPalette.border),
        ),
        child: Text(label, style: TextStyle(color: active ? IdeaPalette.runGreen : IdeaPalette.textMuted, fontSize: 11, fontFamily: 'monospace')),
      ),
    );
  }
}
