'use strict';
'require view';
'require rpc';
'require ui';

/* DaeStudio control page for PonWrt H3C HM2004-DU.
 * Derived from skylink9119/DaeStudio upstream view.js. The panel listens on
 * :2023 while LuCI runs on :80, so the two are cross-origin: we cannot touch
 * the iframe's DOM. Only the proven postMessage bridge (config reads/uploads)
 * is kept, plus a service on/off switch. The panel stays off after flashing
 * per this build's safety policy and is started on demand from here.
 */

var rpcStatus  = rpc.declare({ object: 'luci.daedctl', method: 'status' });
var rpcStart   = rpc.declare({ object: 'luci.daedctl', method: 'start' });
var rpcStop    = rpc.declare({ object: 'luci.daedctl', method: 'stop' });
var rpcRestart = rpc.declare({ object: 'luci.daedctl', method: 'restart' });
var listConfigs = rpc.declare({ object: 'luci.daestudio', method: 'list_openclash_configs' });
var readConfig  = rpc.declare({ object: 'luci.daestudio', method: 'read_openclash_config', params: ['filename'] });

return view.extend({
	load: function() {
		return rpcStatus().catch(function() { return { running: false }; });
	},

	render: function(data) {
		var running = data && data.running === true;
		var panelUrl = 'http://' + window.location.hostname + ':2023';
		var isHttps = window.location.protocol === 'https:';

		var statusText = running ? '运行中' : '已停止';
		var statusStyle = running
			? 'color:#16a34a;font-weight:700;'
			: 'color:#dc2626;font-weight:700;';

		/* The procd service and the panel HTTP listener do not come up
		 * instantly. Refreshing the iframe too early is the main cause of a
		 * blank page after pressing Start. Poll the panel origin with a
		 * no-cors fetch (no CORS headers needed) until it answers. */
		function waitForPanel() {
			var tries = 0;
			function probe() {
				return fetch(panelUrl, { mode: 'no-cors', cache: 'no-store' })
					.then(function() { return true; }, function() { return false; })
					.then(function(ok) {
						if (ok || ++tries >= 20) return ok;
						return new Promise(function(resolve) { setTimeout(resolve, 1000); })
							.then(probe);
					});
			}
			return probe();
		}

		function afterStart(rpcCall, label) {
			ui.showModal(null, E('p', {}, '正在' + label + ' DaeStudio，等待面板就绪…'));
			return rpcCall()
				.then(waitForPanel)
				.then(function(ok) {
					if (ok) { window.location.reload(); return; }
					ui.showModal(null, E('div', {}, [
						E('p', {}, '服务已启动，但面板尚未就绪。请稍候重试或独立打开面板。'),
						E('a', { 'href': panelUrl, 'target': '_blank',
							'rel': 'noopener noreferrer' }, '独立打开面板')
					]));
				})
				.catch(function(e) {
					ui.showModal(null, E('p', {}, label + '失败：' +
						(e && e.message ? e.message : String(e))));
				});
		}

		function action(label, cls, rpcCall) {
			return E('button', {
				'class': 'cbi-button ' + cls,
				'click': function() {
					return rpcCall().then(function() { window.location.reload(); })
						.catch(function(e) {
							ui.showModal(null, E('p', {}, label + '失败：' +
								(e && e.message ? e.message : String(e))));
						});
				}
			}, label);
		}

		var btnStart = E('button', {
			'class': 'cbi-button cbi-button-apply',
			'style': running ? 'display:none;' : '',
			'click': function() { return afterStart(rpcStart, '启动'); }
		}, '启动');
		var btnStop    = action('停止',   'cbi-button-reset',  rpcStop);
		var btnRestart = E('button', {
			'class': 'cbi-button cbi-button-action',
			'style': running ? '' : 'display:none;',
			'click': function() { return afterStart(rpcRestart, '重启'); }
		}, '重启');
		var btnOpen    = E('a', {
			'href': panelUrl, 'target': '_blank', 'rel': 'noopener noreferrer',
			'class': 'cbi-button cbi-button-action',
			'style': 'text-decoration:none;'
		}, '↗ 独立打开面板');

		if (!running) { btnStop.style.display = 'none'; btnRestart.style.display = 'none'; }

		var header = E('div', {
			'style': 'display:flex;align-items:center;gap:10px;flex-wrap:wrap;padding:10px 14px;' +
				'background:#121a2b;color:#f1f5f9;border-radius:10px;'
		}, [
			E('span', { 'style': 'font-weight:600;font-size:14px;margin-right:auto;' },
				'DaeStudio · eBPF 透明代理控制台'),
			E('span', { 'style': statusStyle }, '状态：' + statusText),
			btnStart, btnStop, btnRestart, btnOpen
		]);

		var content;

		if (!running) {
			content = E('div', {
				'style': 'padding:40px 24px;text-align:center;border:1px solid rgba(148,163,184,0.22);' +
					'border-radius:12px;background:rgba(15,23,42,0.35);'
			}, [
				E('h3', { 'style': 'margin:0 0 12px;font-size:18px;' }, 'DaeStudio 当前已停止'),
				E('p', { 'style': 'margin:0 0 12px;opacity:0.85;line-height:1.7;' },
					'本固件按安全策略默认关闭代理面板。点击上方「启动」后即可在此管理节点、策略与分流规则。'),
				E('p', { 'style': 'margin:0;opacity:0.7;line-height:1.7;font-size:13px;' },
					'面板地址：' + panelUrl + '　（仅在服务运行时可访问；首次使用请在面板内导入订阅或节点）')
			]);
		} else if (isHttps) {
			content = E('div', {
				'style': 'padding:32px;border:1px solid rgba(148,163,184,0.22);border-radius:12px;text-align:center;'
			}, [
				E('p', { 'style': 'margin:0 0 14px;' },
					'当前 LuCI 使用 HTTPS，浏览器不允许内嵌 HTTP (:2023) 页面，请独立打开面板。'),
				E('a', {
					'href': panelUrl, 'target': '_blank', 'rel': 'noopener noreferrer',
					'class': 'cbi-button cbi-button-apply'
				}, '立即打开 DaeStudio')
			]);
		} else {
			var frame = E('iframe', {
				'src': panelUrl,
				'style': 'width:100%;flex:1;min-height:640px;border:1px solid rgba(148,163,184,0.22);' +
					'border-radius:12px;background:#090d16;',
				'allow': 'clipboard-write'
			});

			/* postMessage bridge: the panel delegates OpenClash config reads and
			 * file uploads to LuCI (same protocol as upstream DaeStudio view.js). */
			if (this.bridge) window.removeEventListener('message', this.bridge);
			this.bridge = function(event) {
				if (!frame.isConnected || event.source !== frame.contentWindow ||
				    event.origin !== panelUrl ||
				    !['daestudio.openclash', 'daestudio.core'].includes(event.data && event.data.channel)) return;
				var port = event.ports[0];
				if (!port) return;
				var task;
				if (event.data.channel === 'daestudio.core' && event.data.method === 'upload') {
					var file = event.data.file;
					if (!(file instanceof Blob) || file.size > 96 * 1024 * 1024) {
						port.postMessage({ error: '文件无效或过大' }); port.close(); return;
					}
					var fd = new FormData();
					fd.append('sessionid', L.env.sessionid);
					fd.append('filename', '/tmp/daestudio_upload');
					fd.append('filemode', '0600');
					fd.append('filedata', file);
					task = fetch(L.env.cgi_base + '/cgi-upload', { method: 'POST', body: fd })
						.then(function(response) {
							if (!response.ok) throw new Error('cgi-io HTTP ' + response.status);
							return response.json();
						}).then(function(result) {
							if (result.failure || !/^[a-f0-9]{64}$/.test(result.sha256sum) || result.size !== file.size)
								throw new Error(result.message || '上传校验失败');
							return { sha256sum: result.sha256sum };
						});
				} else if (event.data.method === 'list_openclash_configs') task = listConfigs();
				else if (event.data.method === 'read_openclash_config') task = readConfig(event.data.filename);
				else return;
				task.then(function(result) { port.postMessage({ result: result }); },
					function(err) { port.postMessage({ error: String(err.message || err) }); })
					.finally(function() { port.close(); });
			};
			window.addEventListener('message', this.bridge);

			content = frame;
		}

		return E('div', {
			'style': 'display:flex;flex-direction:column;gap:10px;height:calc(100vh - 110px);min-height:680px;'
		}, [ header, content ]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
