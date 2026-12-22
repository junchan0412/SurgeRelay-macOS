(function installSurgeRelayWebActivity(global) {
  const logic = global.SurgeRelayWebLogic;
  if (!logic) throw new Error('web-logic.js must load before web-activity.js');
  const format = global.SurgeRelayWebFormat;
  if (!format) throw new Error('web-format.js must load before web-activity.js');

  function createActivityController(options = {}) {
    const { ui } = options;
    const getState = options.getState || (() => null);

    function render() {
      const state = getState();
      if (!state) return;
      const activity = logic.activityPresentation(state.activity, {
        formatAutomaticPublish: format.formatTime
      });
      ui.status.textContent = activity.statusText;
      if (ui.stages) {
        const stages = logic.activeStageSummary(state.activity?.isWorking ? state.activity.activeStages : []);
        if (ui.stages.textContent !== stages.text) ui.stages.textContent = stages.text;
        ui.stages.title = stages.title;
        ui.stages.hidden = !stages.text;
      }
      const workspaceRefresh = ui.detail?.querySelector('[data-action="update-all"]');
      for (const button of [ui.refresh, workspaceRefresh]) {
        if (!button) continue;
        button.disabled = activity.refreshDisabled;
        button.title = activity.refreshTitle;
        button.setAttribute('aria-label', activity.refreshAriaLabel);
      }
      ui.cancelActivity.hidden = !activity.showCancel;
      ui.cancelActivity.disabled = !activity.canCancel;
      ui.cancelActivity.querySelector('span:last-child').textContent = activity.cancelLabel;
      if (activity.progressVisible) {
        ui.percent.textContent = activity.progressCountText || `${activity.progressPercent}%`;
        ui.progressTrack.hidden = false;
        ui.progressFill.style.width = activity.progressWidth;
      } else {
        ui.percent.textContent = '';
        ui.progressTrack.hidden = true;
        ui.progressFill.style.width = activity.progressWidth;
      }
      ui.latestUpdate.textContent = format.formatDate((state.modules || []).map(module => module.lastUpdatedAt).filter(Boolean).sort().at(-1), '尚未更新');
    }

    return { render };
  }

  global.SurgeRelayWebActivity = {
    createActivityController
  };
})(this);
