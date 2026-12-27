/// 代码编译沙箱支持的语言类型及其真实运行能力声明
enum CodeLanguage {
  javascript,
  html,
  python,
  go,
  java,
  json,
  markdown;

  String get id => switch (this) {
        CodeLanguage.javascript => 'javascript',
        CodeLanguage.html => 'html',
        CodeLanguage.python => 'python',
        CodeLanguage.go => 'go',
        CodeLanguage.java => 'java',
        CodeLanguage.json => 'json',
        CodeLanguage.markdown => 'markdown',
      };

  String get label => switch (this) {
        CodeLanguage.javascript => 'JavaScript',
        CodeLanguage.html => 'HTML / Web',
        CodeLanguage.python => 'Python',
        CodeLanguage.go => 'Go',
        CodeLanguage.java => 'Java',
        CodeLanguage.json => 'JSON',
        CodeLanguage.markdown => 'Markdown',
      };

  String get fileName => switch (this) {
        CodeLanguage.javascript => 'main.js',
        CodeLanguage.html => 'index.html',
        CodeLanguage.python => 'main.py',
        CodeLanguage.go => 'main.go',
        CodeLanguage.java => 'Main.java',
        CodeLanguage.json => 'data.json',
        CodeLanguage.markdown => 'README.md',
      };

  bool get hasEmbeddedMobileRuntime =>
      this == CodeLanguage.javascript ||
      this == CodeLanguage.html ||
      this == CodeLanguage.json ||
      this == CodeLanguage.markdown;

  /// 根据文件名后缀推断代码语言
  static CodeLanguage fromFileName(String name) {
    final lower = name.trim().toLowerCase();
    if (lower.endsWith('.html') || lower.endsWith('.htm') || lower.endsWith('.css') || lower.endsWith('.svg')) {
      return CodeLanguage.html;
    }
    if (lower.endsWith('.py')) return CodeLanguage.python;
    if (lower.endsWith('.go')) return CodeLanguage.go;
    if (lower.endsWith('.java')) return CodeLanguage.java;
    if (lower.endsWith('.json')) return CodeLanguage.json;
    if (lower.endsWith('.md') || lower.endsWith('.markdown') || lower.endsWith('.txt')) {
      return CodeLanguage.markdown;
    }
    return CodeLanguage.javascript;
  }

  String get defaultTemplate => switch (this) {
        CodeLanguage.javascript => '''// 运行于内置脚本沙箱（全平台可用）
function fibonacci(n) {
  let a = 0, b = 1;
  for (let i = 0; i < n; i++) [a, b] = [b, a + b];
  return a;
}

const nums = [1, 2, 3, 4, 5, 6, 7, 8];
console.log("Fib(10) =", fibonacci(10));
console.log("Squares =", nums.map(x => x * x).join(", "));
({ engine: "builtin-js", status: "ready", fib10: fibonacci(10) });
''',
        CodeLanguage.html => '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8" />
  <style>
    body { margin: 0; font-family: system-ui, sans-serif; background: #0f172a; color: #e2e8f0; display: grid; place-items: center; min-height: 100vh; }
    .card { padding: 24px 28px; border-radius: 16px; background: linear-gradient(135deg, #1e293b, #0f172a); border: 1px solid rgba(255,255,255,0.12); box-shadow: 0 18px 40px rgba(0,0,0,0.45); max-width: 420px; }
    button { margin-top: 12px; padding: 8px 16px; border: 0; border-radius: 999px; background: #38bdf8; color: #0f172a; font-weight: 700; cursor: pointer; }
  </style>
</head>
<body>
  <div class="card">
    <h2 style="margin:0 0 8px">DeepCloud Live Web Sandbox</h2>
    <p id="out" style="margin:0;color:#94a3b8;font-size:14px">等待交互触发...</p>
    <button onclick="tick()">点击测试 DOM 与控制台</button>
  </div>
  <script>
    let count = 0;
    function tick() {
      count++;
      document.getElementById('out').textContent = '已执行 DOM 更新次数: ' + count;
      console.log('[HTML Sandbox] click count =', count);
    }
    console.log('HTML 页面已就绪');
  </script>
</body>
</html>
''',
        CodeLanguage.python => '''import sys, platform

def quick_sort(arr):
    if len(arr) <= 1:
        return arr
    pivot = arr[len(arr) // 2]
    left = [x for x in arr if x < pivot]
    mid = [x for x in arr if x == pivot]
    right = [x for x in arr if x > pivot]
    return quick_sort(left) + mid + quick_sort(right)

print(f"Python {platform.python_version()} @ {sys.platform}")
print("Sorted:", quick_sort([9, 3, 7, 1, 8, 2, 5]))
''',
        CodeLanguage.go => '''package main

import (
	"fmt"
	"runtime"
)

func main() {
	fmt.Printf("Go %s (%s/%s)\\n", runtime.Version(), runtime.GOOS, runtime.GOARCH)
	sum := 0
	for i := 1; i <= 10; i++ {
		sum += i
	}
	fmt.Println("Sum 1..10 =", sum)
}
''',
        CodeLanguage.java => '''public class Main {
    public static void main(String[] args) {
        System.out.println("Java Runtime: " + System.getProperty("java.version"));
        int sum = 0;
        for (int i = 1; i <= 10; i++) {
            sum += i;
        }
        System.out.println("Sum 1..10 = " + sum);
    }
}
''',
        CodeLanguage.json => '''{
  "name": "deepcloud-sandbox",
  "version": "1.0.0",
  "description": "本地结构化配置与 JSON Schema 示例",
  "features": [
    "multi-file-workspace",
    "http-debugger",
    "regex-dom-tester"
  ],
  "settings": {
    "encoding": "UTF-8",
    "tabSize": 2,
    "autoSave": true
  }
}
''',
        CodeLanguage.markdown => '''# DeepCloud 代码工作台

欢迎使用纯净的多文件跨端脚本与文档工作台。

## 核心能力
- **多文件工作区**：支持新建、重命名、关闭标签与本地文件读写
- **实时预览**：HTML 页面与 Markdown 文档即改即看
- **调试工具坞**：内置 `HTTP 调试` 与 `RegExp / CSS / XPath` 测试器

> 所有数据默认保留在本地沙箱中，点击「编译运行」可校验文档结构。

```js
console.log("Hello from DeepCloud Sandbox!");
```
''',
      };
}
