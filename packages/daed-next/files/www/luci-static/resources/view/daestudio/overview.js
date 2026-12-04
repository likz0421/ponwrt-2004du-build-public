'use strict';
'require view';
'require rpc';
'require ui';

var callStatus = rpc.declare({ object: 'luci.daedctl', method: 'status' });
var callStart = rpc.declare({ object: 'luci.daedctl', method: 'start' });
var callStop = rpc.declare({ object: 'luci.daedctl', method: 'stop' });

return view.extend({
	load: function() {
		return callStatus();
	},

	render: function(status) {
		var running = !!(status && status.running);
		var panelUrl = 'http://' + window.location.hostname + ':2023';

		function run(fn, failMsg) {
			return function(ev) {
				if (ev) ev.preventDefault();

				// rpcd resolves even when the action failed, so the result has to
				// be inspected; reloading unconditionally hides every failure.
				fn().then(function(res) {
					if (res && res.ok === false) {
						ui.addNotification(null, E('p', {}, failMsg), 'error');
						return;
					}
					window.location.reload();
				}).catch(function(err) {
					ui.addNotification(null,
						E('p', {}, err && err.message ? err.message : String(err)),
						'error');
				});
			};
		}

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, _('DaeStudio')),
			E('div', { 'class': 'cbi-map-descr' },
				_('DaeStudio 面板默认关闭，按需启动；面板独立监听 2023 端口，不在 LuCI 内嵌显示。')),

			E('div', { 'class': 'cbi-section' }, [
				E('div', { 'class': 'cbi-section-node' }, [
					E('div', { 'style': 'display:flex;align-items:center;gap:12px;flex-wrap:wrap;' }, [
						E('strong', {}, _('服务状态：')),
						E('span', {
							'style': 'color:' + (running ? '#16a34a' : '#dc2626') + ';font-weight:600;'
						}, running ? _('运行中') : _('已停止')),

						E('button', {
							'class': 'cbi-button cbi-button-apply',
							'disabled': running ? '' : null,
							'click': run(callStart, _('启动失败，请查看系统日志：logread -e daed-next'))
						}, _('启动')),

						E('button', {
							'class': 'cbi-button cbi-button-reset',
							'disabled': running ? null : '',
							'click': run(callStop, _('停止失败，请查看系统日志：logread -e daed-next'))
						}, _('停止'))
					]),

					E('div', { 'style': 'margin-top:16px;' }, [
						E('a', {
							'href': panelUrl,
							'target': '_blank',
							'rel': 'noopener noreferrer',
							'class': 'cbi-button cbi-button-action'
						}, _('打开 DaeStudio 面板'))
					]),

					E('div', { 'class': 'cbi-section-descr', 'style': 'margin-top:12px;' },
						_('面板地址：') + panelUrl +
						_('。状态文件不可用时，启动会自动把原文件改名保存为 state.json.invalid-<时间戳>，再用 /etc/dae/config.dae 重建，不会删除原数据。'))
				])
			])
		]);
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
