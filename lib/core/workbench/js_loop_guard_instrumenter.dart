/// JS 词法级循环护卫插桩器（跳过注释、字符串/嵌套模板字面量与正则字面量，正确配对 `do...while`）
class JsLoopGuardInstrumenter {
  JsLoopGuardInstrumenter._();

  static String instrument(String code) {
    final len = code.length;
    final out = StringBuffer();
    var i = 0;
    final doStack = <int>[]; // 记录每个尚未配对尾随 `while` 的 `do` 所在层级
    var braceDepth = 0;

    bool isIdentChar(int c) =>
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 36;

    int skipWsAndComments(int pos) {
      var p = pos;
      while (p < len) {
        final ch = code.codeUnitAt(p);
        if (ch == 32 || ch == 9 || ch == 13 || ch == 10) {
          p++;
        } else if (ch == 47 && p + 1 < len && code.codeUnitAt(p + 1) == 47) {
          p += 2;
          while (p < len && code.codeUnitAt(p) != 10) {
            p++;
          }
        } else if (ch == 47 && p + 1 < len && code.codeUnitAt(p + 1) == 42) {
          p += 2;
          while (p + 1 < len && !(code.codeUnitAt(p) == 42 && code.codeUnitAt(p + 1) == 47)) {
            p++;
          }
          p = p + 1 < len ? p + 2 : len;
        } else {
          break;
        }
      }
      return p;
    }

    late int Function(int start, {bool emit}) skipTemplate;

    int skipQuoted(int start, int quote, {bool emit = true}) {
      if (quote == 96) return skipTemplate(start, emit: emit);
      if (emit) out.writeCharCode(quote);
      var pos = start + 1;
      while (pos < len) {
        final ch = code.codeUnitAt(pos);
        if (emit) out.writeCharCode(ch);
        if (ch == 92 && pos + 1 < len) {
          pos++;
          if (emit) out.writeCharCode(code.codeUnitAt(pos));
        } else if (ch == quote) {
          return pos + 1;
        }
        pos++;
      }
      return pos;
    }

    int skipLineComment(int start, {bool emit = true}) {
      var pos = start;
      while (pos < len && code.codeUnitAt(pos) != 10) {
        if (emit) out.writeCharCode(code.codeUnitAt(pos));
        pos++;
      }
      return pos;
    }

    int skipBlockComment(int start, {bool emit = true}) {
      if (emit) out.write('/*');
      var pos = start + 2;
      while (pos < len) {
        if (pos + 1 < len && code.codeUnitAt(pos) == 42 && code.codeUnitAt(pos + 1) == 47) {
          if (emit) out.write('*/');
          return pos + 2;
        }
        if (emit) out.writeCharCode(code.codeUnitAt(pos));
        pos++;
      }
      return pos;
    }

    bool canStartRegex(int slashIdx) {
      var p = slashIdx - 1;
      while (p >= 0 && (code[p] == ' ' || code[p] == '\t' || code[p] == '\r' || code[p] == '\n')) {
        p--;
      }
      if (p < 0) return true;
      final ch = code[p];
      if ((ch == '+' || ch == '-') && p >= 1 && code[p - 1] == ch) return false;
      if ('=([,:;!?{}&|^~+-*%<>'.contains(ch)) return true;
      if (p >= 1 && code[p - 1] == '=' && ch == '>') return true;
      if (isIdentChar(code.codeUnitAt(p))) {
        final end = p + 1;
        while (p >= 0 && isIdentChar(code.codeUnitAt(p))) {
          p--;
        }
        const kws = {'return', 'case', 'in', 'of', 'typeof', 'void', 'delete', 'throw', 'new', 'yield', 'await'};
        return kws.contains(code.substring(p + 1, end));
      }
      return false;
    }

    int skipRegex(int start, {bool emit = true}) {
      if (emit) out.writeCharCode(47);
      var pos = start + 1;
      var inClass = false;
      while (pos < len) {
        final ch = code.codeUnitAt(pos);
        if (emit) out.writeCharCode(ch);
        if (ch == 92 && pos + 1 < len) {
          pos++;
          if (emit) out.writeCharCode(code.codeUnitAt(pos));
        } else if (ch == 91) {
          inClass = true;
        } else if (ch == 93) {
          inClass = false;
        } else if (ch == 47 && !inClass) {
          pos++;
          while (pos < len && isIdentChar(code.codeUnitAt(pos))) {
            if (emit) out.writeCharCode(code.codeUnitAt(pos));
            pos++;
          }
          return pos;
        }
        pos++;
      }
      return pos;
    }

    skipTemplate = (int start, {bool emit = true}) {
      if (emit) out.writeCharCode(96);
      var pos = start + 1;
      while (pos < len) {
        final ch = code.codeUnitAt(pos);
        if (ch == 92 && pos + 1 < len) {
          if (emit) {
            out.writeCharCode(ch);
            out.writeCharCode(code.codeUnitAt(pos + 1));
          }
          pos += 2;
          continue;
        }
        if (ch == 36 && pos + 1 < len && code.codeUnitAt(pos + 1) == 123) {
          if (emit) out.write(r'${');
          pos += 2;
          var depth = 1;
          while (pos < len && depth > 0) {
            final c = code.codeUnitAt(pos);
            if (c == 34 || c == 39 || c == 96) {
              pos = skipQuoted(pos, c, emit: emit);
              continue;
            }
            if (c == 47 && pos + 1 < len && code.codeUnitAt(pos + 1) == 47) {
              pos = skipLineComment(pos, emit: emit);
              continue;
            }
            if (c == 47 && pos + 1 < len && code.codeUnitAt(pos + 1) == 42) {
              pos = skipBlockComment(pos, emit: emit);
              continue;
            }
            if (c == 123) depth++;
            if (c == 125) depth--;
            if (emit) out.writeCharCode(c);
            pos++;
          }
          continue;
        }
        if (emit) out.writeCharCode(ch);
        pos++;
        if (ch == 96) return pos;
      }
      return pos;
    };

    int scanBalanced(int openIdx, {required bool stopAtSemicolon}) {
      var paren = 0, bracket = 0, brace = 0;
      var p = openIdx;
      while (p < len) {
        final ch = code.codeUnitAt(p);
        if (ch == 34 || ch == 39 || ch == 96) {
          p = skipQuoted(p, ch, emit: false);
          continue;
        }
        if (ch == 47 && p + 1 < len && code.codeUnitAt(p + 1) == 47) {
          p = skipLineComment(p, emit: false);
          continue;
        }
        if (ch == 47 && p + 1 < len && code.codeUnitAt(p + 1) == 42) {
          p = skipBlockComment(p, emit: false);
          continue;
        }
        if (ch == 47 && canStartRegex(p)) {
          p = skipRegex(p, emit: false);
          continue;
        }
        if (ch == 40) paren++;
        if (ch == 41) {
          if (!stopAtSemicolon && paren == 1) return p;
          if (paren > 0) paren--;
        }
        if (ch == 91) bracket++;
        if (ch == 93 && bracket > 0) bracket--;
        if (ch == 123) brace++;
        if (ch == 125) {
          if (stopAtSemicolon && paren == 0 && bracket == 0 && brace == 0) return p - 1;
          if (brace > 0) brace--;
        }
        if (stopAtSemicolon && paren == 0 && bracket == 0 && brace == 0) {
          if (ch == 59) return p;
          if (ch == 10) {
            final next = skipWsAndComments(p + 1);
            final nextWord = next < len && isIdentChar(code.codeUnitAt(next))
                ? code.substring(next, () {
                    var e = next;
                    while (e < len && isIdentChar(code.codeUnitAt(e))) {
                      e++;
                    }
                    return e;
                  }())
                : '';
            if (nextWord != 'while' && nextWord != 'else' && nextWord != 'catch' && nextWord != 'finally') {
              return p;
            }
          }
        }
        p++;
      }
      return stopAtSemicolon ? len - 1 : -1;
    }

    while (i < len) {
      final ch = code.codeUnitAt(i);
      if (ch == 34 || ch == 39 || ch == 96) {
        i = skipQuoted(i, ch);
        continue;
      }
      if (ch == 47 && i + 1 < len && code.codeUnitAt(i + 1) == 47) {
        i = skipLineComment(i);
        continue;
      }
      if (ch == 47 && i + 1 < len && code.codeUnitAt(i + 1) == 42) {
        i = skipBlockComment(i);
        continue;
      }
      if (ch == 47 && canStartRegex(i)) {
        i = skipRegex(i);
        continue;
      }
      if (ch == 123) {
        braceDepth++;
        out.writeCharCode(ch);
        i++;
        continue;
      }
      if (ch == 125) {
        if (braceDepth > 0) braceDepth--;
        out.writeCharCode(ch);
        i++;
        continue;
      }
      if (isIdentChar(ch)) {
        final prev = i > 0 ? code.codeUnitAt(i - 1) : 0;
        final start = i;
        while (i < len && isIdentChar(code.codeUnitAt(i))) {
          i++;
        }
        final word = code.substring(start, i);
        final afterDot = prev == 46;
        if (!afterDot && word == 'while' && doStack.isNotEmpty && doStack.last == braceDepth) {
          doStack.removeLast();
          out.write(word);
          continue;
        }
        if (!afterDot && (word == 'while' || word == 'for')) {
          final openIdx = skipWsAndComments(i);
          if (openIdx < len && code.codeUnitAt(openIdx) == 40) {
            final closeIdx = scanBalanced(openIdx, stopAtSemicolon: false);
            if (closeIdx > openIdx) {
              final nextNonWs = skipWsAndComments(closeIdx + 1);
              if (nextNonWs < len && code.codeUnitAt(nextNonWs) == 123) {
                braceDepth++;
                out.write(code.substring(start, nextNonWs + 1));
                out.write(' __wbTick(); ');
                i = nextNonWs + 1;
                continue;
              }
              if (nextNonWs < len && code.codeUnitAt(nextNonWs) == 59) {
                out.write(code.substring(start, nextNonWs));
                out.write('{ __wbTick(); }');
                i = nextNonWs + 1;
                continue;
              }
              if (nextNonWs < len) {
                final stmtEnd = scanBalanced(nextNonWs, stopAtSemicolon: true);
                if (stmtEnd >= nextNonWs) {
                  final bodyRaw = code.substring(nextNonWs, stmtEnd + 1);
                  out.write(code.substring(start, nextNonWs));
                  out.write('{ __wbTick(); ');
                  out.write(instrument(bodyRaw));
                  out.write(' }');
                  i = stmtEnd + 1;
                  continue;
                }
              }
            }
          }
        } else if (!afterDot && word == 'do') {
          final nextNonWs = skipWsAndComments(i);
          if (nextNonWs < len && code.codeUnitAt(nextNonWs) == 123) {
            doStack.add(braceDepth);
            braceDepth++;
            out.write(code.substring(start, nextNonWs + 1));
            out.write(' __wbTick(); ');
            i = nextNonWs + 1;
            continue;
          }
          if (nextNonWs < len) {
            doStack.add(braceDepth);
            final stmtEnd = scanBalanced(nextNonWs, stopAtSemicolon: true);
            if (stmtEnd >= nextNonWs) {
              final bodyRaw = code.substring(nextNonWs, stmtEnd + 1);
              out.write(code.substring(start, nextNonWs));
              out.write('{ __wbTick(); ');
              out.write(instrument(bodyRaw));
              out.write(' }');
              i = stmtEnd + 1;
              continue;
            }
          }
        }
        out.write(word);
        continue;
      }
      out.writeCharCode(ch);
      i++;
    }
    return out.toString();
  }
}
