'use strict';
'require view';
'require rpc';
'require ui';

var rpcStatus = rpc.declare({ object: 'luci.daedctl', method: 'status' });
var rpcStart = rpc.declare({ object: 'luci.daedctl', method: 'start' });
var rpcStop = rpc.declare({ object: 'luci.daedctl', method: 'stop' });
var rpcRestart = rpc.declare({ object: 'luci.daedctl', method: 'restart' });
var listConfigs = rpc.declare({ object: 'luci.daestudio', method: 'list_openclash_configs' });
var readConfig = rpc.declare({ object: 'luci.daestudio', method: 'read_openclash_config', params: ['filename'] });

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

		var btnStart = E('button', {
			'class': 'cbi-button cbi-button-apply',
			'style': running ? 'display:none;' : '',
			'click': function() {
				ui.showModal(null, E('p', {}, '正在启动 DaeStudio…'));
				return rpcStart().then(function() {
					window.location.reload();
				}).catch(function(e) {
					ui.showModal(null, E('p', {}, '启动失败：' + (e && e.message ? e.message : String(e))));
				});
			}
		}, '启动');

		var btnStop = E('button', {
			'class': 'cbi-button cbi-button-reset',
			'style': running ? '' : 'display:none;',
			'click': function() {
				return rpcStop().then(function() {
					window.location.reload();
				}).catch(function(e) {
					ui.showModal(null, E('p', {}, '停止失败：' + (e && e.message ? e.message : String(e))));
				});
			}
		}, '停止');

		var btnRestart = E('button', {
			'class': 'cbi-button cbi-button-action',
			'style': running ? '' : 'display:none;',
			'click': function() {
				return rpcRestart().then(function() {
					window.location.reload();
				}).catch(function(e) {
					ui.showModal(null, E('p', {}, '重启失败：' + (e && e.message ? e.message : String(e))));
				});
			}
		}, '重启');

		var btnOpen = E('a', {
			'href': panelUrl,
			'target': '_blank',
			'rel': 'noopener noreferrer',
			'class': 'cbi-button cbi-button-action',
			'style': 'text-decoration:none;' + (running ? '' : 'display:none;')
		}, '↗ 独立打开面板 (:2023)');

		var content;
		if (!running) {
			content = E('div', {
				'style': 'padding:48px 24px;text-align:center;border:1px solid rgba(148,163,184,0.22);border-radius:12px;background:rgba(15,23,42,0.35);'
			}, [
				E('h3', { 'style': 'margin:0 0 12px;font-size:18px;' }, 'DaeStudio 当前已停止'),
				E('p', { 'style': 'margin:0 0 24px;opacity:0.8;line-height:1.7;' },
					'固件默认关闭代理面板。请点击上方「启动」按钮后在 LuCI 内使用；' +
					'面板地址 ' + panelUrl + ' 仅在服务运行时可访问。')
			]);
		} else if (isHttps) {
			content = E('div', {
				'style': 'padding:32px;border:1px solid rgba(148,163,184,0.22);border-radius:12px;text-align:center;'
			}, [
				E('p', { 'style': 'margin:0 0 14px;' }, '当前 LuCI 使用 HTTPS，浏览器不允许内嵌 HTTP (:2023) 页面，请独立打开面板。'),
				E('a', { 'href': panelUrl, 'target': '_blank', 'rel': 'noopener noreferrer', 'class': 'cbi-button cbi-button-apply' }, '立即打开 DaeStudio')
			]);
		} else {
			var frame = E('iframe', {
				'src': panelUrl,
				'style': 'width:100%;flex:1;min-height:640px;border:1px solid rgba(148,163,184,0.22);border-radius:12px;background:#090d16;',
				'allow': 'clipboard-write'
			});
			if (this.bridge) window.removeEventListener('message', this.bridge);
			this.bridge = function(event) {
				if (!frame.isConnected || event.source !== frame.contentWindow ||
				    event.origin !== panelUrl || !['daestudio.openclash','daestudio.core'].includes(event.data && event.data.channel)) return;
				var port = event.ports[0];
				if (!port) return;
				var task;
				if (event.data.channel === 'daestudio.core' && event.data.method === 'upload') {
					var file = event.data.file;
					if (!(file instanceof Blob) || file.size > 96 * 1024 * 1024) { port.postMessage({error:'文件无效或过大'}); port.close(); return; }
					var data = new FormData();
					data.append('sessionid', L.env.sessionid);
					data.append('filename', '/tmp/daestudio_upload');
					data.append('filemode', '0600');
					data.append('filedata', file);
					task = fetch(L.env.cgi_base + '/cgi-upload', {method:'POST', body:data}).then(function(response) {
						if (!response.ok) throw new Error('cgi-io HTTP ' + response.status);
						return response.json();
					}).then(function(result){
						if (result.failure || !/^[a-f0-9]{64}$/.test(result.sha256sum) || result.size !== file.size)
							throw new Error(result.message || '上传校验失败');
						return {sha256sum:result.sha256sum};
					});
				} else if (event.data.method === 'list_openclash_configs') task = listConfigs();
				else if (event.data.method === 'read_openclash_config') task = readConfig(event.data.filename);
				else return;
				task.then(function(result) { port.postMessage({result:result}); },
					function(err) { port.postMessage({error: String(err.message || err)}); })
					.finally(function() { port.close(); });
			};
			window.addEventListener('message', this.bridge);
			content = frame;
		}

		return E('div', { 'style': 'display:flex;flex-direction:column;gap:10px;height:calc(100vh - 110px);min-height:680px;' }, [
			E('div', { 'style': 'display:flex;align-items:center;gap:10px;flex-wrap:wrap;padding:10px 14px;background:#121a2b;color:#f1f5f9;border-radius:10px;' }, [
				E('span', { 'style': 'font-weight:600;font-size:14px;margin-right:auto;' }, 'DaeStudio · eBPF 透明代理控制台'),
				E('span', { 'style': statusStyle }, '状态：' + statusText),
				btnStart, btnStop, btnRestart, btnOpen
			]),
			content
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
