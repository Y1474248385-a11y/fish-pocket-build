#!/usr/bin/env python3
"""把这份描述文件的签名设置只写到 DshIOS 这一个 target 上。

`xcodebuild ... NAME=VALUE` 传的 build setting 会落在这次构建的**每一个** target 上，
包括 SwiftMath、DshRoot 这些 Swift Package / framework target——它们不支持 provisioning
profile，一传就报 “does not support provisioning profiles”。

写在 project.yml 里也有同样的坑：`options` 和 `settingGroups` 里的东西会被所有 target
继承。只有 target 自己的 `settings.base` 是干净的。

用法（在 app/ 目录下跑）：inject-signing.py <profile-uuid> <team-id>
"""
import sys

if len(sys.argv) < 3:
    sys.exit("usage: inject-signing.py <profile-uuid> <team-id>")

uuid, team = sys.argv[1], sys.argv[2]
path = "project.yml"
src = open(path, encoding="utf-8").read()

marker = "\n  DshIOS:\n"
i = src.find(marker)
if i < 0:
    sys.exit("DshIOS target not found in project.yml")

start = i + len(marker)
lines = src[start:].split("\n")
n = 0
for line in lines:
    # 这个 target 到下一个同级 key（两个空格缩进）为止。
    if line and not line.startswith("    "):
        break
    n += 1
seg = "\n".join(lines[:n])
end = start + len(seg) + (1 if n < len(lines) else 0)

insert = (
    "        CODE_SIGN_STYLE: Manual\n"
    "        CODE_SIGN_IDENTITY: \"Apple Distribution\"\n"
    '        PROVISIONING_PROFILE_SPECIFIER: "%s"\n'
    '        DEVELOPMENT_TEAM: "%s"\n'
) % (uuid, team)

if "    settings:\n      base:\n" in seg:
    seg2 = seg.replace("    settings:\n      base:\n", "    settings:\n      base:\n" + insert, 1)
else:
    seg2 = seg.rstrip("\n") + "\n    settings:\n      base:\n" + insert

src = src[:start] + seg2 + src[end:]
open(path, "w", encoding="utf-8").write(src)
print("signing: DshIOS settings.base -> profile %s, team %s" % (uuid, team))
