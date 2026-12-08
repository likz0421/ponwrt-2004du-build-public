'use strict';
'require view';
'require rpc';
'require ui';

/*
 * DaeStudio control panel.
 *
 * The page only talks to luci.daedctl (/usr/libexec/rpcd/luci.daedctl) and
 * never embeds the panel in an iframe: a stopped service, a 503 panel or an
 * HTTPS dashboard would all show up as a blank frame. "打开面板" always opens
 * the real panel in a new tab, which also keeps its own login out of LuCI.
 */

var callStatus = rpc.declare({ object: 'luci.daedctl', method: 'status', expect: {} });
var callStart = rpc.declare({ object: 'luci.daedctl', method: 'start', expect: {} });
var callStop = rpc.declare({ object: 'luci.daedctl', method: 'stop', expect: {} });
var callRestart = rpc.declare({ object: 'luci.daedctl', method: 'restart', expect: {} });
var callLogsPanel = rpc.declare({ object: 'luci.daedctl', method: 'logs_panel', expect: { lines: [] } });
var callLogsCore = rpc.declare({ object: 'luci.daedctl', method: 'logs_core', expect: { lines: [] } });
var callCheckUpdate = rpc.declare({ object: 'luci.daedctl', method: 'check_update', expect: {} });
var callDoctor = rpc.declare({ object: 'luci.daedctl', method: 'doctor', expect: { checks: [] } });

var CSS = [
	'.ds-page{display:flex;flex-direction:column;gap:14px}',
	'.ds-head{display:flex;align-items:center;gap:10px;flex-wrap:wrap}',
	'.ds-title{font-size:20px;font-weight:600;margin:0}',
	'.ds-badge{display:inline-flex;align-items:center;gap:6px;padding:2px 10px;border-radius:999px;font-size:12px;font-weight:600;border:1px solid transparent}',
	'.ds-badge::before{content:"";width:7px;height:7px;border-radius:50%;background:currentColor}',
	'.ds-on{color:var(--success-color-high,#2e7d32);background:var(--success-color-low,#e8f5e9);border-color:var(--success-color-medium,#a5d6a7)}',
	'.ds-warn{color:var(--warning-color-high,#b26a00);background:var(--warning-color-low,#fff8e1);border-color:var(--warning-color-medium,#ffd54f)}',
	'.ds-off{color:var(--text-color-low,#777);background:var(--background-color-low,#eee);border-color:var(--border-color-medium,#ccc)}',
	'.ds-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(280px,1fr));gap:14px}',
	'.ds-card{border:1px solid var(--border-color-medium,#ddd);border-radius:10px;background:var(--background-color-high,#fff);padding:14px 16px}',
	'.ds-card h3{margin:0 0 10px;font-size:14px;font-weight:600;color:var(--text-color-medium,#444);display:flex;align-items:center;gap:8px;flex-wrap:wrap}',
	'.ds-hint{font-weight:400;font-size:12px;color:var(--text-color-low,#888)}',
	'.ds-rows{display:flex;flex-direction:column;gap:8px}',
	'.ds-row{display:flex;align-items:baseline;justify-content:space-between;gap:12px;font-size:13px}',
	'.ds-key{color:var(--text-color-low,#777);white-space:nowrap}',
	'.ds-val{color:var(--text-color-high,#222);text-align:right;word-break:break-all}',
	'.ds-val.mono{font-family:var(--font-monospace,monospace);font-size:12px}',
	'.ds-actions{display:flex;gap:8px;flex-wrap:wrap;margin-top:12px}',
	'.ds-actions .btn{min-width:88px}',
	'.ds-tabs{display:flex;gap:4px;border-bottom:1px solid var(--border-color-medium,#ddd);margin-top:2px}',
	'.ds-tab{padding:8px 14px;font-size:13px;cursor:pointer;border:0;background:none;color:var(--text-color-low,#777);border-bottom:2px solid transparent}',
	'.ds-tab.active{color:var(--primary-color-high,#1976d2);border-bottom-color:var(--primary-color-high,#1976d2);font-weight:600}',
	'.ds-panel{padding-top:14px}',
	'.ds-check{display:flex;gap:10px;align-items:flex-start;padding:9px 0;border-bottom:1px dashed var(--border-color-low,#eee)}',
	'.ds-check:last-child{border-bottom:0}',
	'.ds-dot{width:9px;height:9px;border-radius:50%;margin-top:6px;flex:none}',
	'.ds-dot.ok{background:var(--success-color-high,#2e7d32)}',
	'.ds-dot.bad{background:var(--error-color-high,#c62828)}',
	'.ds-check-t{font-size:13px;font-weight:600;color:var(--text-color-high,#222)}',
	'.ds-check-d{font-size:12px;color:var(--text-color-low,#777);word-break:break-all}',
	'.ds-logbox{margin:0;padding:10px 12px;max-height:440px;overflow:auto;border-radius:8px;font-family:var(--font-monospace,monospace);font-size:12px;line-height:1.55;white-space:pre-wrap;word-break:break-all;background:var(--background-color-low,#f6f6f6);border:1px solid var(--border-color-low,#eee)}',
	'.ds-empty{padding:22px;text-align:center;color:var(--text-color-low,#888);font-size:13px}',
	'.ds-alert{padding:10px 12px;border-radius:8px;font-size:13px;border:1px solid transparent;margin-top:10px}',
	'.ds-alert.ok{background:var(--success-color-low,#e8f5e9);border-color:var(--success-color-medium,#a5d6a7);color:var(--success-color-high,#2e7d32)}',
	'.ds-alert.bad{background:var(--error-color-low,#ffebee);border-color:var(--error-color-medium,#ef9a9a);color:var(--error-color-high,#c62828)}',
	'.ds-alert.info{background:var(--background-color-low,#f6f6f6);border-color:var(--border-color-medium,#ddd);color:var(--text-color-medium,#444)}'
].join('');

/* Replacement for dom.content(): accepts a node, a string or a nested array. */
function setContent(el, node) {
	el.replaceChildren();

	(function add(n) {
		if (n === null || n === undefined || n === '' || n === false)
			return;

		if (Array.isArray(n)) {
			n.forEach(add);
			return;
		}

		el.appendChild((typeof n === 'object' && n.nodeType) ? n : document.createTextNode(String(n)));
	})(node);

	return el;
}

function badge(text, kind) {
	return E('span', { class: 'ds-badge ds-' + kind }, text);
}

function row(key, value, mono) {
	return E('div', { class: 'ds-row' }, [
		E('span', { class: 'ds-key' }, key),
		E('span', { class: 'ds-val' + (mono ? ' mono' : '') },
			(value === null || value === undefined || value === '') ? '—' : String(value))
	]);
}

/* Every RPC call is bounded. rpcd can block for a long time while an init
 * script restarts a service, and LuCI's own XHR timeout is far longer than
 * anyone will wait — an unbounded call is what used to leave the header
 * buttons greyed out forever after a failed start. */
function withTimeout(promise, ms, label) {
	return new Promise(function(resolve, reject) {
		var settled = false;
		var timer = setTimeout(function() {
			if (settled)
				return;
			settled = true;
			reject(new Error((label || '请求') + '超时（' + (ms / 1000) + ' 秒）'));
		}, ms);

		promise.then(function(v) {
			if (settled)
				return;
			settled = true;
			clearTimeout(timer);
			resolve(v);
		}, function(e) {
			if (settled)
				return;
			settled = true;
			clearTimeout(timer);
			reject(e);
		});
	});
}

function panelUrl() {
	return 'http://' + window.location.hostname + ':2023/';
}

return view.extend({
	load: function() {
		// Never let a slow rpcd stall the whole page: a status call that hangs
		// used to leave the view on "正在加载视图" with no way to recover.
		return withTimeout(callStatus(), 10000, '状态查询')
			.catch(function() { return {}; });
	},

	render: function(status) {
		this.status = status || {};
		this.tab = 'overview';
		this.logSource = 'panel';
		this.logs = { panel: null, core: null };
		this.doctor = null;
		this.update = null;
		this.updateBox = E('div', {});

		this.headEl = E('div', { class: 'ds-head' });
		this.tabsEl = E('div', { class: 'ds-tabs' });
		this.bodyEl = E('div', { class: 'ds-panel' });

		var styleEl = document.createElement('style');
		styleEl.textContent = CSS;

		var page = E('div', { class: 'ds-page' }, [
			styleEl,
			this.headEl,
			this.tabsEl,
			this.bodyEl
		]);

		this.renderHead();
		this.renderTabs();
		this.renderBody();

		return page;
	},

	/* ---------- header ---------- */

	renderHead: function() {
		var self = this;
		var s = this.status;
		var running = s.running === true;
		var healthy = s.healthy === true
			|| (running && s.panel_up === true && s.state_ok === true);
		var unhealthy = running && !healthy;
		var startLabel = unhealthy ? '修复' : '启动';
		var loading = !s.version && !running;

		setContent(this.headEl, [
			E('h2', { class: 'ds-title' }, 'DaeStudio'),
			badge(loading ? '加载中' : (healthy ? '运行中' : (unhealthy ? '异常' : '已停止')),
				loading ? 'off' : (healthy ? 'on' : (unhealthy ? 'warn' : 'off'))),
			E('span', { class: 'ds-hint' }, s.version || '版本未知'),
			loading ? E('span', { class: 'ds-hint' }, '正在获取服务状态…') : '',
			unhealthy ? E('span', { class: 'ds-hint' },
				'进程存活但面板或状态异常，点击"修复"会重建状态并重启') : '',
			E('div', { class: 'ds-actions' }, [
				(function() {
					var b = E('button', {
						class: 'btn cbi-button cbi-button-positive',
						click: function() { self.handleService('start'); }
					}, startLabel);
					/* LuCI E() uses setAttribute, which treats disabled="false"
					 * as disabled. Set the DOM property directly instead.
					 *
					 * The button is only disabled while an action is in flight
					 * (see handleService). It must never be disabled from status
					 * alone: an unreachable or stale status used to leave it grey
					 * with no way to recover short of a reboot. */
					b.disabled = false;
					return b;
				})(),
				(function() {
					var b = E('button', {
						class: 'btn cbi-button cbi-button-negative',
						click: function() { self.handleService('stop'); }
					}, '停止');
					b.disabled = false;
					return b;
				})(),
				(function() {
					var b = E('button', {
						class: 'btn cbi-button',
						click: function() { self.handleService('restart'); }
					}, '重启');
					b.disabled = false;
					return b;
				})(),
				E('button', {
					class: 'btn cbi-button cbi-button-action',
					click: function() { window.open(panelUrl(), '_blank', 'noopener'); }
				}, '打开面板')
			])
		]);
	},

	/* ---------- tabs ---------- */

	renderTabs: function() {
		var self = this;
		var defs = [ [ 'overview', '概览' ], [ 'doctor', '诊断' ], [ 'logs', '日志' ] ];

		setContent(this.tabsEl, defs.map(function(d) {
			return E('button', {
				class: 'ds-tab' + (self.tab === d[0] ? ' active' : ''),
				click: function() {
					if (self.tab === d[0])
						return;
					self.tab = d[0];
					self.renderTabs();
					self.renderBody();
				}
			}, d[1]);
		}));
	},

	renderBody: function() {
		if (this.tab === 'overview')
			this.renderOverview();
		else if (this.tab === 'doctor')
			this.renderDoctor();
		else
			this.renderLogs();
	},

	/* ---------- overview ---------- */

	renderOverview: function() {
		var self = this;
		var s = this.status;

		var service = E('div', { class: 'ds-card' }, [
			E('h3', {}, [ '服务状态', E('span', { class: 'ds-hint' }, 'daed-next') ]),
			E('div', { class: 'ds-rows' }, [
				row('运行状态', s.running ? '运行中' : '已停止'),
				row('服务健康', s.healthy === true ? '正常'
					: ((s.running === true && s.panel_up === true && s.state_ok === true) ? '正常' : '异常')),
				row('进程 PID', s.pid, true),
				row('运行时长', s.uptime),
				row('开机自启', s.enabled ? '已启用' : '未启用'),
				row('面板端口', s.panel_up ? '2023 正在监听' : '未监听'),
				row('面板版本', s.version)
			])
		]);

		var core = E('div', { class: 'ds-card' }, [
			E('h3', {}, [ '核心与配置', E('span', { class: 'ds-hint' }, 'dae') ]),
			E('div', { class: 'ds-rows' }, [
				row('dae 核心', s.core_running ? '运行中' : '未运行'),
				row('核心 PID', s.core_pid, true),
				row('配置文件', s.config, true),
				row('配置可读', s.config_ok ? '正常' : '缺失或为空'),
				row('状态文件', s.state_ok ? '正常' : '不可用（启动时自动留档）'),
				row('状态文件大小', String(s.state_bytes || 0) + ' 字节')
			])
		]);

		var update = E('div', { class: 'ds-card' }, [
			E('h3', {}, [ '版本与更新', E('span', { class: 'ds-hint' }, 'GitHub Release') ]),
			E('div', { class: 'ds-rows' }, [
				row('当前版本', s.version),
				row('最新版本', this.update ? this.update.latest : '未检查')
			]),
			E('div', { class: 'ds-actions' }, [
				E('button', {
					class: 'btn cbi-button cbi-button-action',
					click: function() { self.handleCheckUpdate(); }
				}, '检查更新')
			]),
			this.updateBox
		]);

		var shortcuts = E('div', { class: 'ds-card' }, [
			E('h3', {}, [ '快捷操作' ]),
			E('div', { class: 'ds-rows' }, [
				row('面板地址', panelUrl(), true),
				row('Web 端口', '2023（HTTP）')
			]),
			E('div', { class: 'ds-actions' }, [
				E('button', {
					class: 'btn cbi-button',
					click: function() { window.open(panelUrl(), '_blank', 'noopener'); }
				}, '新窗口打开'),
				E('button', {
					class: 'btn cbi-button',
					click: function() { self.handleCopyDiagnosis(); }
				}, '复制诊断信息')
			])
		]);

		setContent(this.bodyEl, E('div', { class: 'ds-grid' }, [ service, core, update, shortcuts ]));
	},

	/* ---------- doctor ---------- */

	renderDoctor: function() {
		var self = this;

		if (this.doctor === null) {
			setContent(this.bodyEl, E('div', { class: 'ds-empty' }, '正在检查…'));

			withTimeout(callDoctor(), 20000, '系统自检').then(function(res) {
				self.doctor = (res && res.checks) || [];
				if (self.tab === 'doctor')
					self.renderDoctor();
			}).catch(function() {
				self.doctor = [];
				if (self.tab === 'doctor')
					self.renderDoctor();
			});
			return;
		}

		var checks = this.doctor;
		var bad = checks.filter(function(c) { return c.ok !== true; }).length;

		var rows = checks.map(function(c) {
			return E('div', { class: 'ds-check' }, [
				E('span', { class: 'ds-dot ' + (c.ok ? 'ok' : 'bad') }),
				E('div', {}, [
					E('div', { class: 'ds-check-t' }, c.title),
					E('div', { class: 'ds-check-d' }, c.detail)
				])
			]);
		});

		if (checks.length === 0)
			rows = [ E('div', { class: 'ds-empty' }, '没有获取到检查结果') ];

		setContent(this.bodyEl, E('div', { class: 'ds-card' }, [
			E('h3', {}, [
				'系统自检',
				E('span', { class: 'ds-hint' },
					checks.length ? (bad === 0 ? '全部通过' : bad + ' 项需要处理') : '')
			]),
			bad > 0 ? E('div', { class: 'ds-alert bad' }, '带红点的项目会影响代理或面板正常工作。') : '',
			E('div', { class: 'ds-rows' }, rows),
			E('div', { class: 'ds-actions' }, [
				E('button', {
					class: 'btn cbi-button',
					click: function() {
						self.doctor = null;
						self.renderDoctor();
					}
				}, '重新检查')
			])
		]));
	},

	/* ---------- logs ---------- */

	renderLogs: function() {
		var self = this;
		var source = this.logSource;
		var lines = this.logs[source];

		var tabs = E('div', { class: 'ds-tabs' }, [
			E('button', {
				class: 'ds-tab' + (source === 'panel' ? ' active' : ''),
				click: function() { self.logSource = 'panel'; self.renderLogs(); }
			}, '面板日志'),
			E('button', {
				class: 'ds-tab' + (source === 'core' ? ' active' : ''),
				click: function() { self.logSource = 'core'; self.renderLogs(); }
			}, '核心日志')
		]);

		var body;
		if (lines === null) {
			body = E('div', { class: 'ds-empty' }, '正在读取…');
			this.loadLogs(source);
		}
		else if (lines.length === 0) {
			body = E('div', { class: 'ds-empty' }, '暂无日志');
		}
		else {
			body = E('pre', { class: 'ds-logbox' }, lines.join('\n'));
		}

		setContent(this.bodyEl, E('div', { class: 'ds-card' }, [
			E('h3', {}, [
				'服务日志',
				E('span', { class: 'ds-hint' },
					source === 'panel' ? 'logread -e daed-next（最近 200 行）'
						: '/var/log/dae/dae.log（最近 200 行）')
			]),
			tabs,
			body,
			E('div', { class: 'ds-actions' }, [
				E('button', {
					class: 'btn cbi-button',
					click: function() {
						self.logs[source] = null;
						self.renderLogs();
					}
				}, '刷新')
			])
		]));
	},

	loadLogs: function(source) {
		var self = this;
		var call = (source === 'core') ? callLogsCore : callLogsPanel;

		withTimeout(call, 15000, '读取日志').then(function(res) {
			self.logs[source] = (res && res.lines) || [];
			if (self.tab === 'logs' && self.logSource === source)
				self.renderLogs();
		}).catch(function() {
			self.logs[source] = [ '读取日志失败或超时，请检查 rpcd 是否正常' ];
			if (self.tab === 'logs' && self.logSource === source)
				self.renderLogs();
		});
	},

	/* ---------- handlers ---------- */

	handleService: function(action) {
		var self = this;
		var call = (action === 'start') ? callStart
			: (action === 'stop') ? callStop : callRestart;
		var st = this.status || {};
		var repairing = action === 'start' && st.running === true
			&& !(st.healthy === true
				|| (st.panel_up === true && st.state_ok === true));
		var label = (action === 'start') ? (repairing ? '修复' : '启动')
			: (action === 'stop') ? '停止' : '重启';

		/* Buttons are disabled only while the call is in flight, and are
		 * re-enabled unconditionally afterwards. Previously a call that never
		 * settled (rpcd blocking on the init script) left every button grey
		 * with no way back, which is what "启动按钮是灰色" was. */
		var buttons = Array.prototype.slice.call(
			this.headEl.querySelectorAll('button'));
		buttons.forEach(function(b) { b.disabled = true; });

		ui.addNotification(null, E('p', {}, '正在' + label + '服务…'), 'info');

		var restore = function() {
			buttons.forEach(function(b) { b.disabled = false; });
		};

		return withTimeout(call(), 30000, label).then(function(res) {
			if (res && res.ok === true) {
				ui.addNotification(null, E('p', {}, '服务已' + label), 'info');
			}
			else {
				ui.addNotification(null,
					E('p', {}, label + '失败，请查看 /tmp/luci.daedctl.log'), 'danger');
			}

			return withTimeout(callStatus(), 10000, '状态查询')
				.then(function(s) { self.status = s || {}; })
				.catch(function() { self.status = {}; })
				.then(function() {
					restore();
					self.renderHead();
					if (self.tab === 'overview')
						self.renderOverview();
				});
		}).catch(function(err) {
			ui.addNotification(null, E('p', {}, '调用失败：' + err), 'danger');

			self.status = {};
			restore();
			self.renderHead();
		});
	},

	handleCheckUpdate: function() {
		var self = this;

		setContent(this.updateBox, E('div', { class: 'ds-alert info' }, '正在查询 GitHub…'));

		return withTimeout(callCheckUpdate(), 25000, '检查更新').then(function(res) {
			self.update = res || {};

			if (self.update.error) {
				setContent(self.updateBox,
					E('div', { class: 'ds-alert bad' }, '检查失败：' + self.update.error));
				return;
			}

			if (self.update.has_update === true) {
				var alert = E('div', { class: 'ds-alert bad' }, [
					E('strong', {}, '有新版本 ' + (self.update.latest || '')),
					'（当前 ' + (self.update.current || '') + '）。请从 Release 下载对应架构的包更新。'
				]);

				if (self.update.url) {
					alert.appendChild(E('a', {
						href: self.update.url,
						target: '_blank',
						rel: 'noopener noreferrer'
					}, ' 查看 Release'));
				}

				setContent(self.updateBox, alert);
			}
			else {
				setContent(self.updateBox,
					E('div', { class: 'ds-alert ok' },
						'已是最新版本（' + (self.update.current || '') + '）。'));
			}

			/* Rebuild the card so the "最新版本" row matches the result; the
			   alert box itself is kept and re-attached. */
			if (self.tab === 'overview')
				self.renderOverview();
		}).catch(function(err) {
			setContent(self.updateBox,
				E('div', { class: 'ds-alert bad' }, '检查失败：' + err));
		});
	},

	handleCopyDiagnosis: function() {
		var s = this.status;
		var text = [
			'DaeStudio 诊断信息',
			'版本: ' + (s.version || '未知'),
			'运行: ' + (s.running ? '是' : '否') + '  PID: ' + (s.pid || '-') + '  时长: ' + (s.uptime || '-'),
			'开机自启: ' + (s.enabled ? '是' : '否'),
			'面板端口: ' + (s.panel_up ? '监听' : '未监听'),
			'dae 核心: ' + (s.core_running ? '运行中' : '未运行') + '  PID: ' + (s.core_pid || '-'),
			'配置: ' + (s.config || '-') + ' (' + (s.config_ok ? '正常' : '异常') + ')',
			'状态文件: ' + (s.state_ok ? '正常' : '异常') + '  ' + (s.state_bytes || 0) + ' 字节'
		].join('\n');

		if (navigator.clipboard && navigator.clipboard.writeText) {
			navigator.clipboard.writeText(text).then(function() {
				ui.addNotification(null, E('p', {}, '诊断信息已复制'), 'info');
			}).catch(function() {
				ui.addNotification(null, E('pre', {}, text), 'warning');
			});
		}
		else {
			ui.addNotification(null, E('pre', {}, text), 'warning');
		}
	}
});
