"""
write_gd.py — 可靠的 GDScript 文件写入工具

用途：接收 base64 编码的文件内容，解码后写入目标 .gd 文件。
      绕过 PowerShell 换行/编码/BOM 问题。

用法：
  1. 在 PowerShell 中将要写入的内容 base64 编码
  2. 将 base64 字符串和目标路径传给本脚本
  3. 或在 PowerShell 中动态生成一个临时 .py 脚本调用本逻辑

PowerShell 端生成命令：
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($content)
  $b64 = [Convert]::ToBase64String($bytes)

然后嵌入到临时 .py 中：
  import base64
  b64 = '你的base64字符串'
  data = base64.b64decode(b64)
  content = data.decode('utf-8')
  path = r"目标文件路径.gd"
  with open(path, 'w', encoding='utf-8') as f:
      f.write(content)
"""

import base64
import sys
import os

def write_from_b64(b64_string, target_path):
    """Decode base64 string and write to target_path."""
    data = base64.b64decode(b64_string)
    content = data.decode("utf-8")
    with open(target_path, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"Wrote {len(content)} chars, {content.count(chr(10))} lines to {target_path}")

if __name__ == "__main__":
    if len(sys.argv) == 3:
        b64 = sys.argv[1]
        path = sys.argv[2]
        write_from_b64(b64, path)
    else:
        print("Usage: python write_gd.py <base64_string> <target_path>")
        print("Or: from write_gd import write_from_b64; write_from_b64(b64, path)")
