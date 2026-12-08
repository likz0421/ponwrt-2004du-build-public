#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Patch the pinned luci-app-pon-onu-backup view and ACL.

Everything here is deliberately structural rather than text-exact: the pinned
ipk and the upstream git HEAD can drift, and a build that hard-fails on a
cosmetic upstream edit is worse than one that patches what it can.

Three independent problems are fixed:

1.  A hanging CLI used to block `load()` forever, leaving the page stuck on
    "正在加载视图". Every fs.exec call is now wrapped in a hard timeout, and
    load() itself can never reject, so the page always renders.

2.  Provisioning called the CLI directly. The CLI serialises /etc/config/network
    with its own writer that escapes a single quote as \\' — libuci has no
    backslash handling inside single quotes, so the file becomes unparseable
    and every uci/get returns ubus code 9, taking LAN and DHCP down with it.
    Provisioning now goes through /usr/libexec/pon-provision, which validates
    the result with the real uci and rolls back if it does not load.

3.  The upload handler reported the English success sentence in a way that
    read as an error, and never checked the file actually landed. It now stats
    the upload and reports in Chinese.
"""

import json
import re
import sys

MAIN_JS = sys.argv[1]
ACL_JSON = sys.argv[2]

GUARD = "/usr/libexec/pon-provision"
TIMEOUT_MS = 15000


# --------------------------------------------------------------------------
# brace matching
# --------------------------------------------------------------------------

def find_block(src, start_pat):
    """Return (start, end) of the `{ ... }` body that follows start_pat.

    `start_pat` must match up to and including the opening brace. String and
    comment contents are skipped so braces inside them cannot confuse us.
    """
    m = re.search(start_pat, src)
    if not m:
        return None

    i = m.end() - 1          # index of the opening brace
    depth = 0
    n = len(src)
    while i < n:
        c = src[i]
        if c in "'\"":
            quote = c
            i += 1
            while i < n:
                if src[i] == "\\":
                    i += 2
                    continue
                if src[i] == quote:
                    break
                i += 1
            i += 1
            continue
        if src[i] == "/" and i + 1 < n and src[i + 1] == "/":
            while i < n and src[i] != "\n":
                i += 1
            continue
        if src[i] == "/" and i + 1 < n and src[i + 1] == "*":
            i = src.find("*/", i + 2)
            if i < 0:
                return None
            i += 2
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return (m.start(), i + 1)
        i += 1
    return None


# --------------------------------------------------------------------------
# main.js
# --------------------------------------------------------------------------

src = open(MAIN_JS, encoding="utf-8").read()
orig = src

# ---- 1. timeout plumbing + guard path ------------------------------------

if "function execCli(" not in src:
    anchor = "var CLI = '/usr/sbin/pon-onu-backup';"
    if anchor not in src:
        print("ERROR: main.js has no CLI anchor; upstream layout changed?")
        sys.exit(1)

    inject = (anchor + """

/* Guarded provisioning entry point. It runs the CLI, then verifies with the
 * real uci that /etc/config/network still loads, rolling back if it does not.
 * Calling the CLI directly can leave the network config unparseable, which
 * kills LAN, DHCP and the whole LuCI network page in one go. */
var PROVISION_CLI = '__GUARD__';

/* fs.exec has no timeout of its own. A CLI call that blocks (PON driver not
 * ready, link query stuck) used to hang load() forever and leave the page on
 * "正在加载视图". Every call is now bounded. */
function execTimeout(cmd, args, ms) {
	return new Promise(function(resolve, reject) {
		var settled = false;
		var timer = setTimeout(function() {
			if (settled)
				return;
			settled = true;
			reject(new Error(_('命令执行超时（' + ((ms || __TIMEOUT__) / 1000) + ' 秒）：' + cmd)));
		}, ms || __TIMEOUT__);

		fs.exec(cmd, args).then(function(res) {
			if (settled)
				return;
			settled = true;
			clearTimeout(timer);
			resolve(res);
		}, function(err) {
			if (settled)
				return;
			settled = true;
			clearTimeout(timer);
			reject(err);
		});
	});
}

/* Same contract as the upstream run(), but for an arbitrary command and with
 * a hard timeout. */
function execCli(cmd, args) {
	return execTimeout(cmd, args).then(function(res) {
		var reply;

		if (res.stderr && res.stderr.trim())
			console.warn(cmd + ':', res.stderr.trim());

		try {
			reply = JSON.parse(res.stdout || '{}');
		} catch (e) {
			throw new Error(_('The backup tool returned an unreadable response.'));
		}

		if (res.code !== 0 || reply.ok === false)
			throw new Error(reply.error || _('Operation failed.'));

		return reply;
	});
}
""").replace("__GUARD__", GUARD).replace("__TIMEOUT__", str(TIMEOUT_MS))

    src = src.replace(anchor, inject, 1)
    print("patched: execTimeout/execCli injected")

# ---- 2. run()/optional() get the timeout --------------------------------

if "function execTimeout(" in src and "fs.exec(CLI, args)" in src:
    src = src.replace(
        "return fs.exec(CLI, args).then(function(res) {",
        "return execTimeout(CLI, args).then(function(res) {",
        1,
    )
    print("patched: run() now bounded by a timeout")

# ---- 3. load() can never reject -----------------------------------------

load_block = find_block(src, r"\tload: function\(\) \{")
if load_block:
    new_load = """	load: function() {
		// 只做本地命令，且每一条都有硬超时。关键：load() 绝不 reject——
		// 任何一条命令卡住或失败都只影响它自己的那一格，页面一定渲染出来。
		return Promise.all([
			run([ 'status' ]).catch(function() { return { version: '', backups: [] }; }),
			run([ 'list' ]).catch(function() { return { backups: [] }; }),
			optional([ 'config', 'show' ], {})
		]).then(function(results) {
			return {
				status: results[0] || {},
				detail: null,
				list: results[1] || { backups: [] },
				prov: results[2] || {},
				update: null
			};
		}).catch(function() {
			return { status: {}, detail: null, list: { backups: [] }, prov: {}, update: null };
		});
	}"""
    src = src[: load_block[0]] + new_load + src[load_block[1]:]
    print("patched: load() cannot reject")
else:
    print("WARN: load() block not found; left as-is")

# ---- 4. provisioning goes through the guard -----------------------------

prov_call = "run([ 'provision', '--config', JSON.stringify(config) ])"
if prov_call in src:
    src = src.replace(
        prov_call,
        "execCli(PROVISION_CLI, [ JSON.stringify(config) ])",
        1,
    )
    print("patched: provisioning uses the guarded wrapper")
elif "execCli(PROVISION_CLI" not in src:
    print("ERROR: provisioning call site not found; upstream layout changed?")
    sys.exit(1)

# ---- 5. upload: verify, and report in Chinese ---------------------------

up_block = find_block(src, r"\thandleUpload: function\(\) \{")
if up_block:
    new_upload = """	handleUpload: function() {
		return ui.uploadFile(UPLOAD_PATH).then(function() {
			// 上传返回成功不等于文件真的落盘了：目录不存在或权限不足时
			// cgi-io 可能静默失败。这里 stat 一次，落盘了才报成功。
			return fs.stat(UPLOAD_PATH).then(function(st) {
				var size = (st && st.size) ? Number(st.size) : 0;

				if (!size)
					throw new Error(_('文件已上传但大小为 0，请重新选择备份文件。'));

				notify(_('上传成功：%s（%s）。点击“恢复已上传文件”即可应用。')
					.format(UPLOAD_PATH, formatSize(size)), 'info');
			}).catch(function(e) {
				notify(_('上传失败：%s').format(e.message || e), 'danger');
			});
		}).catch(function(e) {
			notify(_('上传失败：%s').format(e.message || e), 'danger');
		});
	}"""
    src = src[: up_block[0]] + new_upload + src[up_block[1]:]
    print("patched: upload verifies the file and reports in Chinese")
else:
    print("WARN: handleUpload() block not found; left as-is")

# ---- 6. a failed "恢复已上传文件" must say why ---------------------------

restore_uploaded = find_block(src, r"\thandleRestoreUploaded: function\(\) \{")
if restore_uploaded:
    body = src[restore_uploaded[0]:restore_uploaded[1]]
    if "fs.stat(UPLOAD_PATH)" not in body:
        probe = """	handleRestoreUploaded: function() {
		var identityEl = document.getElementById('pon-board-identity');
		var withIdentity = identityEl ? identityEl.checked : true;
		var args = [ 'restore', UPLOAD_PATH, '--target', 'all' ];

		if (!withIdentity)
			args.push('--skip-identity');

		// 没上传过就点恢复，是最常见的误操作。先确认文件在，再弹确认框。
		return fs.stat(UPLOAD_PATH).catch(function() {
			throw new Error(_('还没有上传备份文件，请先点击“上传备份文件”。'));
		}).then(function() {
			if (!window.confirm(_('Restore the uploaded backup? This replaces the current configuration%s.')
				.format(withIdentity ? _(' and board identity images') : '')))
				return null;

			return run(args).then(function(reply) {
				var report = reply.report || {};

				notify(_('恢复完成。UCI：%s。板端标识：%s。请重启设备。')
					.format((report.restored_uci || []).join(', ') || '-',
						(report.restored_identity || []).join(', ') || '-'), 'info');
			}).catch(function(e) {
				notify(_('恢复失败：%s').format(e.message || e), 'danger');
			});
		}).catch(function(e) {
			notify(_('恢复失败：%s').format(e.message || e), 'danger');
		});
	}"""
        src = src[: restore_uploaded[0]] + probe + src[restore_uploaded[1]:]
        print("patched: restore-uploaded checks the file first")

if src == orig:
    print("ERROR: main.js was not modified at all")
    sys.exit(1)

open(MAIN_JS, "w", encoding="utf-8").write(src)

# --------------------------------------------------------------------------
# ACL: allow the guarded wrapper
# --------------------------------------------------------------------------

acl = json.load(open(ACL_JSON, encoding="utf-8"))

changed = False
for scope in ("read", "write"):
    for _, grant in acl.items():
        files = grant.get(scope, {}).get("file")
        if not isinstance(files, dict):
            continue
        key = "%s *" % GUARD
        if scope == "write" and key not in files:
            files[key] = ["exec"]
            changed = True
            print("patched: ACL grants exec on %s" % key)

# The upload handler now stats the uploaded file, which needs read access.
for _, grant in acl.items():
    files = grant.get("read", {}).get("file")
    if not isinstance(files, dict):
        continue
    key = "/tmp/pon-onu-backup/upload.tar.gz"
    if files.get(key) != ["read"]:
        files[key] = ["read"]
        changed = True
        print("patched: ACL grants read on the uploaded file")

if not changed:
    print("note: ACL already up to date")

json.dump(acl, open(ACL_JSON, "w", encoding="utf-8"), indent="\t", ensure_ascii=False)
open(ACL_JSON, "a", encoding="utf-8").write("\n")

print("OK")
