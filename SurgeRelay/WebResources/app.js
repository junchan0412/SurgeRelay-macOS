const ui = {
  body: document.body,
  operationDialog: document.querySelector('#operation-dialog'),
  operationTitle: document.querySelector('#operation-title'),
  operationContent: document.querySelector('#operation-content'),
  operationClose: document.querySelector('#operation-close'),
  sidebar: document.querySelector('.sidebar'),
  detailPane: document.querySelector('#detail'),
  list: document.querySelector('#module-list'),
  overview: document.querySelector('#overview-button'),
  history: document.querySelector('#history-button'),
  tools: document.querySelector('#tools-button'),
  connection: document.querySelector('#connection-status'),
  detail: document.querySelector('#detail-content'),
  search: document.querySelector('#search-input'),
  clearSearch: document.querySelector('#clear-search'),
  searchStatus: document.querySelector('#search-status'),
  filterRow: document.querySelector('#filter-row'),
  scopeFilter: document.querySelector('#scope-filter'),
  failureFilter: document.querySelector('#failure-filter'),
  add: document.querySelector('#add-button'),
  refresh: document.querySelector('#refresh-button'),
  back: document.querySelector('#mobile-back'),
  mobileTitle: document.querySelector('#mobile-title'),
  workspaceName: document.querySelector('#workspace-name'),
  mobileWorkspaceName: document.querySelector('#mobile-workspace-name'),
  status: document.querySelector('#activity-status'),
  stages: document.querySelector('#activity-stages'),
  percent: document.querySelector('#activity-percent'),
  progressTrack: document.querySelector('#progress-track'),
  progressFill: document.querySelector('#progress-fill'),
  cancelActivity: document.querySelector('#activity-cancel'),
  latestUpdate: document.querySelector('#latest-update'),
  moduleDialog: document.querySelector('#module-dialog'),
  moduleDialogMessage: document.querySelector('#module-dialog-message'),
  moduleDialogBusy: document.querySelector('#module-dialog-busy'),
  moduleForm: document.querySelector('#module-form'),
  commonCategories: document.querySelector('#common-categories'),
  iconURLPreview: document.querySelector('#icon-url-preview'),
  outputPathPreview: document.querySelector('#output-path-preview'),
  outputPathNote: document.querySelector('#output-path-note'),
  dialogTitle: document.querySelector('#dialog-title'),
  saveModule: document.querySelector('#save-module-button'),
  advancedMaster: document.querySelector('#advanced-master'),
  advancedContent: document.querySelector('#advanced-master-content'),
  advancedOptions: document.querySelector('#advanced-options'),
  nativeNote: document.querySelector('#native-module-note'),
  confirmDialog: document.querySelector('#confirm-dialog'),
  confirmTitle: document.querySelector('#confirm-title'),
  confirmMessage: document.querySelector('#confirm-message'),
  confirmCancel: document.querySelector('#confirm-cancel'),
  confirmAccept: document.querySelector('#confirm-accept'),
  toast: document.querySelector('#toast')
};

const webLogic = window.SurgeRelayWebLogic;
if (!webLogic) throw new Error('web-logic.js must load before app.js');

const webOptions = window.SurgeRelayWebOptions;
if (!webOptions) throw new Error('web-options.js must load before app.js');
const { scriptHubDefaults, advancedGroups } = webOptions;

const webFormat = window.SurgeRelayWebFormat;
if (!webFormat) throw new Error('web-format.js must load before app.js');
const { formatDate, highlightCode } = webFormat;

const webMarkup = window.SurgeRelayWebMarkup;
if (!webMarkup) throw new Error('web-markup.js must load before app.js');

const webSidebar = window.SurgeRelayWebSidebar;
if (!webSidebar) throw new Error('web-sidebar.js must load before app.js');

const webActivity = window.SurgeRelayWebActivity;
if (!webActivity) throw new Error('web-activity.js must load before app.js');

const webAPI = window.SurgeRelayWebAPI;
if (!webAPI) throw new Error('web-api.js must load before app.js');
const apiClient = webAPI.createAPIClient({
  fetch: window.fetch.bind(window),
  Headers: window.Headers,
  location: window.location,
  history: window.history,
  prompt: message => window.prompt(message)
});

const webState = window.SurgeRelayWebState;
if (!webState) throw new Error('web-state.js must load before app.js');

const webEditor = window.SurgeRelayWebEditor;
if (!webEditor) throw new Error('web-editor.js must load before app.js');

const webFeedback = window.SurgeRelayWebFeedback;
if (!webFeedback) throw new Error('web-feedback.js must load before app.js');

const webPreview = window.SurgeRelayWebPreview;
const webTools = window.SurgeRelayWebTools;
if (!webTools) throw new Error('web-tools.js must load before app.js');
if (!webPreview) throw new Error('web-preview.js must load before app.js');

const webDetail = window.SurgeRelayWebDetail;
if (!webDetail) throw new Error('web-detail.js must load before app.js');

let state = null;
let selectedID = null;
let mobileListScrollY = 0;
let editingID = null;
let showFailuresOnly = false;
let stateRevision = 0;
let stateRequest = 0;
let workspaceEpoch = 0;
let workspaceSwitching = false;
let currentWorkspace = null;
let currentRuntimeID = null;
let latestReceivedRuntimeID = null;
let receivedStateRevision = -1;
let appliedActivityRevision = -1;
const retiredRuntimeIDs = new Set();
const pendingModuleSaveActions = new Set();
let hasAppliedState = false;
let workspaceQueue = Promise.resolve();
let stateApplySequence = 0;
const mobileLayout = window.matchMedia('(max-width: 700px)');
const moduleEditor = webEditor.createModuleEditorController({
  ui,
  logic: webLogic,
  markup: webMarkup,
  scriptHubDefaults,
  advancedGroups,
  document,
  window,
  mobileLayout,
  setTimeout: window.setTimeout.bind(window),
  clearTimeout: window.clearTimeout.bind(window)
});
const feedback = webFeedback.createFeedbackController({
  ui,
  document,
  window,
  navigator,
  setTimeout: window.setTimeout.bind(window),
  clearTimeout: window.clearTimeout.bind(window)
});
const {
  openDialog,
  closeDialog,
  askConfirmation,
  resolveConfirmation,
  resetHorizontalScroll,
  copyText,
  showToast
} = feedback;
const previewController = webPreview.createWorkspacePreviewController({
  api: (...args) => api(...args),
  document,
  highlightCode,
  askConfirmation,
  showToast
});
const toolsController = webTools.createToolsController({
  ui, api: (...args) => api(...args), copyText,
  document, getState: () => state, getSelectedID: () => selectedID
});
const publishingController = webDetail.createPublishingController({
  ui, api: (...args) => api(...args), markup: webMarkup,
  openDialog, closeDialog, askConfirmation, showToast,
  getState: () => state || { modules: [] },
  onVersionRestored: id => previewController.refreshVersionBaseline(id),
  refreshState: () => loadState(false, true)
});
ui.operationClose.addEventListener('click', publishingController.close);
ui.operationContent.addEventListener('click', publishingController.handleClick);
ui.operationContent.addEventListener('change', publishingController.updateSelection);
const detailController = webDetail.createDetailController({
  ui,
  markup: webMarkup,
  logic: webLogic,
  previewController,
  toolsController,
  api: (...args) => api(...args),
  document,
  formatDate,
  getState: () => state,
  getSelectedID: () => selectedID,
  getPendingModuleSaveIDs: () => pendingModuleSaveActions,
  normalizeSelection: () => { normalizeSelection(); }
});
const renderDetail = (animate = true) => detailController.renderDetail(animate);
const library = createLibrary();
const sidebarController = webSidebar.createSidebarController({
  ui,
  document,
  selectItem,
  filterLibrary: library.filter,
  getState: () => state,
  getSelectedID: () => selectedID,
  getFailuresOnly: () => showFailuresOnly,
  setFailuresOnly: value => { showFailuresOnly = Boolean(value); }
});
const activityController = webActivity.createActivityController({
  ui,
  getState: () => state
});
const stateEventController = webState.createStateEventController({
  EventSource: window.EventSource,
  document,
  setInterval: window.setInterval.bind(window),
  clearInterval: window.clearInterval.bind(window),
  setTimeout: window.setTimeout.bind(window),
  clearTimeout: window.clearTimeout.bind(window),
  loadState: (...args) => loadState(...args),
  applyState: (...args) => applyState(...args),
  applyActivity: (activity, context) => applyActivity(activity, context),
  getWorkspaceID: () => currentWorkspace?.id || null,
  getRuntimeID: () => currentRuntimeID,
  fetchActivity: () => api('/api/activity'),
  isWorking: () => Boolean(state?.activity?.isWorking),
  establishSession: () => apiClient.establishSession(),
  onConnectionChange: status => {
    if (!ui.connection) return;
    ui.connection.textContent = ({ connected: '已连接', connecting: '连接中', reconnecting: '正在重连', polling: '定时同步', paused: '已暂停' })[status];
    ui.connection.dataset.status = status;
  }
});

apiClient.initializeAccessToken();
initializeHistoryState();

moduleEditor.installAdvancedOptions();

ui.search.addEventListener('input', sidebarController.render);
ui.search.addEventListener('keydown', sidebarController.handleSearchKeydown);
ui.clearSearch?.addEventListener('click', sidebarController.clearSearch);
ui.scopeFilter?.addEventListener('click', () => {
  sidebarController.setScope('all');
  sidebarController.render();
  (ui.list.querySelector('.module-open') || ui.search).focus({ preventScroll: true });
});
ui.failureFilter.addEventListener('click', sidebarController.toggleFailuresOnly);
ui.add.addEventListener('click', () => openEditor());
ui.refresh.addEventListener('click', updateAll);
ui.cancelActivity.addEventListener('click', cancelCurrentWork);
ui.overview?.addEventListener('click', () => selectItem('overview'));
ui.history?.addEventListener('click', () => selectItem('activity'));
ui.tools?.addEventListener('click', () => selectItem('tools'));
ui.back.addEventListener('click', navigateBackToList);
ui.advancedMaster.addEventListener('click', () => moduleEditor.animateAdvancedResize(ui.advancedMaster.getAttribute('aria-expanded') !== 'true'));
ui.advancedOptions.addEventListener('click', event => {
  const summary = event.target.closest('.option-group > summary');
  if (!summary) return;
  event.preventDefault();
  moduleEditor.animateOptionGroup(summary.parentElement);
});
ui.moduleForm.elements.sourceURL.addEventListener('input', () => {
  moduleEditor.updateNativeModuleState();
  updateOutputPathPreview();
  moduleEditor.scheduleNameLookup({ api, updateOutputPathPreview });
});
ui.moduleForm.elements.sourceFormat.addEventListener('change', moduleEditor.updateNativeModuleState);
ui.moduleForm.elements.outputFormat.addEventListener('change', () => {
  moduleEditor.updateNativeModuleState();
  moduleEditor.refreshOutputFolders(state, null, Boolean(editingID));
  updateOutputPathPreview();
});
ui.moduleForm.elements.refreshIntervalMinutes?.addEventListener('change', moduleEditor.updateRefreshPolicy);
ui.moduleForm.elements.name.addEventListener('input', event => {
  moduleEditor.handleNameInput(event.target.value);
  updateOutputPathPreview();
});
ui.moduleForm.elements.outputFolder.addEventListener('change', updateOutputPathPreview);
ui.moduleForm.elements.storageLocation.addEventListener('change', () => {
  moduleEditor.refreshOutputFolders(state);
  updateOutputPathPreview();
});
ui.moduleForm.elements.outputFileName.addEventListener('input', updateOutputPathPreview);
ui.moduleForm.elements.iconURL.addEventListener('input', moduleEditor.updateIconURLPreview);
document.querySelectorAll('.close-module-dialog').forEach(button => button.addEventListener('click', () => requestCloseEditor()));
ui.moduleDialog.addEventListener('click', async event => {
  const copyButton = event.target.closest('[data-action="copy-output-path"]');
  if (copyButton) {
    await copyText(ui.outputPathPreview?.textContent || '', copyButton);
    return;
  }
  if (event.target === ui.moduleDialog) requestCloseEditor();
});
ui.moduleDialog.addEventListener('cancel', event => { event.preventDefault(); requestCloseEditor(); });
ui.moduleForm.addEventListener('submit', saveModule);
ui.commonCategories?.addEventListener('change', moduleEditor.selectCommonCategory);
ui.confirmCancel.addEventListener('click', () => resolveConfirmation(false));
ui.confirmAccept.addEventListener('click', () => resolveConfirmation(true));
ui.confirmDialog.addEventListener('click', event => { if (event.target === ui.confirmDialog) resolveConfirmation(false); });
ui.list.addEventListener('click', handleListClick);
ui.list.addEventListener('keydown', sidebarController.handleListKeydown);
ui.detail.addEventListener('click', handleDetailClick);
ui.detail.addEventListener('change', handleDetailChange);
ui.detail.addEventListener('keydown', detailController.handleTabKeydown);
window.addEventListener('popstate', handleHistoryNavigation);
window.addEventListener('keydown', event => {
  if (event.defaultPrevented || event.isComposing || ui.moduleDialog.open || ui.confirmDialog.open || ui.operationDialog.open) return;
  const command = (event.metaKey || event.ctrlKey) && !event.altKey;
  const editable = event.target?.closest?.('input, textarea, select, [contenteditable="true"]');
  if ((command && event.key.toLowerCase() === 'k') || (!command && !event.altKey && event.key === '/' && !editable)) {
    event.preventDefault();
    if (mobileLayout.matches && ui.body.classList.contains('has-selection')) showModuleList(true, false);
    ui.search.focus();
    ui.search.select();
  }
  if (command && event.key.toLowerCase() === 's' && detailController.getTab() === 'preview') {
    const module = state?.modules.find(item => item.id === selectedID);
    if (module) { event.preventDefault(); previewController.savePreview(module); }
  }
});
mobileLayout.addEventListener?.('change', syncResponsiveNavigation);
document.addEventListener('visibilitychange', () => { if (document.hidden) previewController.flushDrafts(); });
window.addEventListener('pagehide', () => { previewController.flushDrafts(); stateEventController.close(); });
window.addEventListener('beforeunload', event => {
  previewController.flushDrafts();
  if (editorDirty() || previewController.hasUnsavedChanges) { event.preventDefault(); event.returnValue = ''; }
});
window.addEventListener('pageshow', event => { if (event.persisted) stateEventController.start(); });

apiClient.establishSession()
  .catch(error => showToast(error.message, true))
  .finally(() => loadState(true, true).finally(startStateEvents));

async function api(path, options = {}) {
  const epoch = workspaceEpoch;
  const id = currentWorkspace?.id;
  const isWrite = (options.method || 'GET') !== 'GET';
  if (isWrite && workspaceSwitching) throw new Error('正在切换工作区，请稍后重试。');
  const scopedOptions = isWrite && id && !['/api/session', '/api/source/name'].includes(path)
    ? { ...options, headers: { ...options.headers, 'X-Relay-Workspace': id } } : options;
  const result = await apiClient.request(path, scopedOptions);
  if (epoch !== workspaceEpoch) throw new Error('已切换工作区，旧请求结果已忽略。');
  return result;
}

async function loadState(initial = false, renderCurrentDetail = false) {
  const request = ++stateRequest;
  const revision = stateRevision;
  try {
    const next = await api('/api/state');
    if (request !== stateRequest || revision !== stateRevision) return;
    await applyState(next, initial, renderCurrentDetail);
  } catch (error) { showToast(error.message, true); }
}

function applyState(next, initial = false, renderCurrentDetail = false) {
  if (currentWorkspace?.id && !next.workspace?.id) return Promise.resolve(false);
  const runtimeID = typeof next.runtimeID === 'string' ? next.runtimeID : null;
  const revision = Number.isSafeInteger(next.revision) ? next.revision : null;
  if (currentRuntimeID && !runtimeID) return Promise.resolve(false);
  if (runtimeID) {
    if (retiredRuntimeIDs.has(runtimeID)) return Promise.resolve(false);
    if (latestReceivedRuntimeID !== runtimeID) {
      if (latestReceivedRuntimeID) retiredRuntimeIDs.add(latestReceivedRuntimeID);
      latestReceivedRuntimeID = runtimeID; receivedStateRevision = -1;
    }
    if (revision != null && revision <= receivedStateRevision) return workspaceQueue.then(() => currentRuntimeID === runtimeID && currentWorkspace?.id === next.workspace?.id);
    if (revision != null) receivedStateRevision = revision;
  }
  const sequence = ++stateApplySequence;
  stateRevision += 1;
  const incomingID = next.workspace?.id || 'legacy-origin';
  const previousID = currentWorkspace?.id || 'legacy-origin';
  const changesWorkspace = hasAppliedState && (incomingID !== previousID || runtimeID !== currentRuntimeID);
  if (changesWorkspace) {
    workspaceSwitching = true; workspaceEpoch += 1; mobileListScrollY = 0;
    pendingModuleSaveActions.clear();
    library.resetWorkspace();
    detailController.resetWorkspace(); publishingController.resetWorkspace(); sidebarController.resetWorkspace();
    resolveConfirmation(false);
    ui.moduleDialog.close?.(); ui.saveModule.disabled = false; moduleEditor.resetNameLookup('', false);
    selectedID = null; editingID = null; showFailuresOnly = false; ui.search.value = '';
    state = null; ui.list.innerHTML = ''; ui.detail.innerHTML = '<p role="status">正在切换工作区…旧草稿会保留。</p>';
    const entry = webState.listHistoryEntry(location);
    history.replaceState(entry.state, '', entry.url);
  }
  workspaceQueue = workspaceQueue.catch(() => {}).then(async () => {
    if (sequence !== stateApplySequence) return false;
    const workspaceChangedByID = (next.workspace?.id || 'legacy-origin') !== (currentWorkspace?.id || 'legacy-origin');
    const switchedFromDisplayed = hasAppliedState && (workspaceChangedByID || runtimeID !== currentRuntimeID);
    await previewController.switchWorkspace(next.workspace, runtimeID);
    toolsController.switchWorkspace(next.workspace, runtimeID);
    if (sequence !== stateApplySequence) return false;
    if (runtimeID === currentRuntimeID && revision != null && revision < appliedActivityRevision && state) {
      next = { ...next, activity: state.activity };
    } else {
      if (runtimeID !== currentRuntimeID) appliedActivityRevision = -1;
      if (revision != null) appliedActivityRevision = revision;
    }
    currentWorkspace = next.workspace || null; currentRuntimeID = runtimeID; workspaceSwitching = false;
    const workspaceName = String(next.workspace?.name || '').trim() || '默认工作区';
    for (const label of [ui.workspaceName, ui.mobileWorkspaceName]) {
      label.textContent = workspaceName; label.title = workspaceName;
      label.setAttribute('aria-label', `当前工作区：${workspaceName}`);
    }
    if (switchedFromDisplayed) {
      selectedID = null; editingID = null; showFailuresOnly = false; ui.search.value = '';
      initial = false; renderCurrentDetail = true;
      showToast(`${workspaceChangedByID ? '已切换工作区' : '已重新连接工作区'}${next.workspace?.name ? `：${next.workspace.name}` : ''}，旧草稿已保留。`);
    }
    if (!hasAppliedState) initial = true;
    const previous = state;
    const previousSelectedID = selectedID;
    state = next;
    library.sync(initial || switchedFromDisplayed);
    moduleEditor.updateBusyState(state.activity);
    if (initial) {
      const initialSelection = webState.resolveInitialSelection(next, {
        requestedModuleID: webState.moduleIDFromLocation(location),
        isMobile: mobileLayout.matches
      });
      selectedID = initialSelection.selectedID;
      ui.body.classList.toggle('has-selection', initialSelection.hasSelection);
    }
    const selectionChanged = normalizeSelection(next) || previousSelectedID !== selectedID;
    ui.body.classList.toggle('has-selection', Boolean(selectedID));
    syncResponsiveNavigation();
    if (initial || renderCurrentDetail || selectionChanged) {
      sidebarController.render();
      activityController.render();
      renderDetail(false);
    } else {
      patchLiveState(previous, next);
      activityController.render();
    }
    stateEventController.syncActivityPolling?.();

    hasAppliedState = true;
    return true;
  }).catch(error => { workspaceSwitching = false; showToast(error.message, true); return false; });
  return workspaceQueue;
}

function applyActivity(activity, context = {}) {
  if (workspaceSwitching || !state || !activity || (context.workspaceID && context.workspaceID !== currentWorkspace?.id)) return;
  if (context.runtimeID && context.runtimeID !== currentRuntimeID) return;
  if (context.source === 'sse' && currentRuntimeID && context.runtimeID !== currentRuntimeID) return;
  if (Number.isSafeInteger(context.revision)) {
    if (context.revision <= appliedActivityRevision) return;
    appliedActivityRevision = context.revision;
  }
  const previousWorking = Boolean(state.activity?.isWorking);
  state = { ...state, activity };
  activityController.render();
  moduleEditor.updateBusyState(activity);
  detailController.patchPendingModuleSaves();
  toolsController.patchStatus();
  // When a bulk update finishes, refresh module rows/details once.
  if (previousWorking && !activity.isWorking && context.source !== 'sse') {
    loadState(false, true);
  } else {
    stateEventController.syncActivityPolling?.();
  }
}

function fallbackSelection(snapshot = state) {
  return webState.fallbackSelection(snapshot, mobileLayout.matches);
}

function normalizeSelection(snapshot = state) {
  const result = webState.normalizeSelection(snapshot, selectedID, mobileLayout.matches);
  selectedID = result.selectedID;
  return result.changed;
}

function startStateEvents() {
  stateEventController.start();
}

function patchLiveState(previous, next) {
  if (!previous) {
    sidebarController.render();
    return;
  }

  const previousList = webLogic.sidebarListSignature(previous);
  const nextList = webLogic.sidebarListSignature(next);
  if (previousList !== nextList) sidebarController.render();

  detailController.patchLiveDetail(previous, next);
}

function updateOutputPathPreview() {
  moduleEditor.updateOutputPathPreview({ state, editingID });
  showDuplicate();
}

function handleListClick(event) {
  if (event.target.closest('.module-toggle')) return;
  const row = event.target.closest('.module-row');
  if (row) selectItem(row.dataset.id);
}

async function handleDetailClick(event) {
  const source = event.target.closest('[data-action]');
  const action = source?.dataset.action;
  if (!action) return;
  const module = state.modules.find(item => item.id === selectedID);
  switch (action) {
  case 'retry-module-save':
  case 'cancel-module-save': {
    const saveID = source.dataset.saveId;
    if (source.disabled || pendingModuleSaveActions.has(saveID)) break;
    const epoch = workspaceEpoch;
    pendingModuleSaveActions.add(saveID);
    source.disabled = true;
    detailController.patchPendingModuleSaves();
    try {
      const operation = action === 'retry-module-save' ? 'retry' : 'cancel';
      const result = await api(`/api/module-saves/${saveID}/${operation}`, { method: 'POST' });
      if (epoch !== workspaceEpoch) break;
      showToast(result.message);
      await loadState(false, false);
    } catch (error) { if (epoch === workspaceEpoch) showToast(error.message, true); }
    finally {
      if (epoch === workspaceEpoch) {
        pendingModuleSaveActions.delete(saveID);
        detailController.patchPendingModuleSaves();
        source.disabled = false;
      }
    }
    break;
  }
  case 'version-history': if (module) await publishingController.openVersions(module); break;
  case 'publish-selected': publishingController.openSelected(module?.id || null); break;
  case 'publish-github': await publishingController.openGitHub(); break;
  case 'publish-results': await publishingController.showLastResult(); break;
  case 'compare-sync': if (module) await publishingController.openSync(module); break;
  case 'add-module': openEditor(); break;
  case 'update-all': await updateAll(); break;
  case 'show-activity': selectItem('activity'); break;
  case 'show-module': {
    const id = state.modules.find(item => item.id.toLowerCase() === source.dataset.id?.toLowerCase())?.id;
    if (!id) break;
    if (!ui.list.querySelector(`.module-row[data-id="${id}"]`)) {
      sidebarController.setScope('all');
      ui.search.value = '';
    }
    selectItem(id);
    if (!mobileLayout.matches) ui.list.querySelector('.module-row.selected')?.scrollIntoView?.({ block: 'nearest' });
    break;
  }
  case 'filter-modules':
  case 'show-attention': {
    library.clear();
    const scope = action === 'show-attention' ? 'all' : source.dataset.scope;
    sidebarController.setScope(scope);
    showFailuresOnly = action === 'show-attention';
    ui.search.value = '';
    const first = webLogic.sidebarModules(state.modules, { scope, failuresOnly: showFailuresOnly })[0];
    if (mobileLayout.matches) {
      mobileListScrollY = 0;
      showModuleList(true, true, first?.id);
    } else if (first) {
      selectItem(first.id);
      ui.list.querySelector('.module-open')?.focus?.();
    }
    break;
  }
  case 'update-module':
    if (module) {
      if (webLogic.serverCooldownRemaining(module) > 0) { showToast(`服务器冷却至 ${formatDate(module.serverRetryAfter)}，手动更新也需等待。`, true); break; }
      try { const result = await api(`/api/modules/${module.id}/update`, { method: 'POST' }); showToast(result.message); await loadState(false, true); }
      catch (error) { showToast(error.message, true); }
    }
    break;
  case 'reset-detail-order': detailController.changeOrder('reset'); break;
  case 'tab-info': detailController.showTab('info'); break;
  case 'tab-preview': detailController.showTab('preview'); break;
  case 'copy-module': if (module) openEditor({ ...module, id: null, name: '', sourceURL: '', sourceFormat: 'automatic', outputFileName: '', customIconURL: '', iconURL: '' }, true); break;
  case 'edit': if (module) openEditor(module); break;
  case 'delete': if (module) await deleteModule(module); break;
  case 'copy-history': {
    const text = detailController.historyRecordText(Number(source.dataset.historyIndex));
    if (text) await copyText(text, source);
    break;
  }
  case 'copy': await copyText(source.dataset.value, source); break;
  case 'copy-preview': await copyText(previewController.text, source); break;
  case 'save-preview': if (module) await previewController.savePreview(module); break;
  case 'compare-preview': previewController.comparePreview(); break;
  case 'recover-draft': previewController.recoverDraft(); break;
  case 'discard-draft': await previewController.discardDraft(); break;
  case 'restore-preview': if (module) await previewController.restorePreview(module); break;
  case 'retry-preview': await previewController.retryPreview(); break;
  case 'reset-arguments': if (module) await resetArguments(module); break;
  case 'accept-override': if (module) await acceptOverride(module); break;
  }
}

async function acceptOverride(module) {
  try {
    const result = await api(`/api/modules/${module.id}/override-conflict`, { method: 'POST' });
    showToast(result.message);
    await loadState(false, true);
  } catch (error) { showToast(error.message, true); }
}

async function handleDetailChange(event) {
  if (event.target.id === 'detail-field-order') return detailController.changeOrder('field', event.target.value);
  if (event.target.id === 'detail-action-order') return detailController.changeOrder('action', event.target.value);
  const input = event.target.closest('[data-argument-key]');
  if (!input) return;
  const value = input.type === 'checkbox' ? String(input.checked) : input.value;
  try { await api(`/api/modules/${selectedID}/arguments`, { method: 'PUT', json: { key: input.dataset.argumentKey, value } }); showToast('模块参数已更新'); }
  catch (error) { showToast(error.message, true); }
}

function selectItem(id, pushHistory = true) {
  if (id !== selectedID && guardPreview(() => selectItem(id, pushHistory))) return;
  if (!state) return;
  if (!['overview', 'activity', 'tools'].includes(id) && !state.modules.some(module => module.id === id)) id = fallbackSelection();
  if (!id) { showModuleList(pushHistory); return; }
  const cameFromList = mobileLayout.matches && !ui.body.classList.contains('has-selection');
  if (cameFromList) mobileListScrollY = window.scrollY;
  selectedID = id; detailController.setTab('info'); ui.body.classList.add('has-selection');
  syncResponsiveNavigation();
  if (pushHistory) {
    const entry = webState.detailHistoryEntry(location, id, cameFromList);
    history.pushState(entry.state, '', entry.url);
  }
  sidebarController.render(); renderDetail(false);
  if (pushHistory) window.scrollTo({ left: 0, top: 0, behavior: 'instant' });
  else resetHorizontalScroll();
  if (mobileLayout.matches) {
    const heading = ui.detail.querySelector?.('h1');
    if (heading) { heading.tabIndex = -1; heading.focus?.({ preventScroll: true }); }
  }
}

function syncResponsiveNavigation() {
  const detailVisible = ui.body.classList.contains('has-selection');
  if (ui.sidebar) {
    ui.sidebar.inert = mobileLayout.matches && detailVisible;
    ui.sidebar.setAttribute('aria-hidden', String(mobileLayout.matches && detailVisible));
  }
  if (ui.detailPane) ui.detailPane.inert = mobileLayout.matches && !detailVisible;
}

function initializeHistoryState() {
  const transition = webState.initialHistoryTransition(location, history.state);
  if (!transition) return;
  history.replaceState(transition.replace.state, '', transition.replace.url);
  if (transition.push) history.pushState(transition.push.state, '', transition.push.url);
}

function showModuleList(replaceHistory = false, restoreFocus = true, focusID = selectedID) {
  const epoch = workspaceEpoch;
  selectedID = null;
  detailController.setTab('info');
  ui.body.classList.remove('has-selection');
  syncResponsiveNavigation();
  resetHorizontalScroll();
  if (replaceHistory) {
    const entry = webState.listHistoryEntry(location);
    history.replaceState(entry.state, '', entry.url);
  }
  sidebarController.render();
  renderDetail(false);
  if (mobileLayout.matches) {
    window.requestAnimationFrame(() => {
      if (epoch !== workspaceEpoch || ui.body.classList.contains('has-selection')) return;
      if (restoreFocus) {
        const row = [...ui.list.querySelectorAll('.module-row')].find(row => row.dataset.id === focusID);
        (row?.querySelector('.module-open') || ui.search).focus({ preventScroll: true });
      }
      if (restoreFocus) window.scrollTo({ top: mobileListScrollY, left: 0, behavior: 'instant' });
    });
  }
}

function navigateBackToList() {
  if (guardPreview(navigateBackToList)) return;
  if (!mobileLayout.matches) return;
  if (webState.mobileBackAction(history.state) === 'back') history.back();
  else showModuleList(true);
}

function handleHistoryNavigation(event) {
  const target = webState.historyNavigationTarget(location, event.state, mobileLayout.matches, fallbackSelection());
  if (target.action === 'show-list') {
    showModuleList(false);
    return;
  }
  selectItem(target.moduleID, false);
}

let editorBaseline = null;
function openEditor(module = null, copying = false) {
  const editorState = moduleEditor.populateModuleForm(module, {
    state,
  });
  editingID = editorState.editingID;
  if (copying) {
    ui.dialogTitle.textContent = '添加模块'; ui.saveModule.textContent = '添加';
    moduleEditor.resetNameLookup('', false); editorState.focusTarget = ui.moduleForm.elements.sourceURL;
  }
  editorBaseline = JSON.stringify(moduleEditor.collectModuleFields());
  updateOutputPathPreview();
  openDialog(ui.moduleDialog);
  const formContent = ui.moduleDialog.querySelector('.form-content');
  if (formContent) formContent.scrollTop = 0;
  setTimeout(() => editorState.focusTarget?.focus(), 180);
}

async function saveModule(event) {
  event.preventDefault();
  const epoch = workspaceEpoch;
  const form = ui.moduleForm.elements;
  const existingModule = editingID ? state.modules.find(module => module.id === editingID) : null;
  const editorFields = moduleEditor.collectModuleFields();
  const validation = webLogic.validateModuleEditorFields(editorFields);
  if (validation) {
    ui.moduleDialogMessage.textContent = validation.message;
    ui.moduleDialogMessage.hidden = false;
    form[validation.field]?.focus();
    return;
  }
  const payload = webLogic.moduleEditorPayload(editorFields, {
    existingModule
  });
  ui.saveModule.disabled = true;
  try {
    const path = editingID ? `/api/modules/${editingID}` : '/api/modules';
    const result = await api(path, { method: editingID ? 'PUT' : 'POST', json: payload });
    await closeDialog(ui.moduleDialog);
    showToast(result.message);
    await loadState(false, true);
  } catch (error) {
    if (epoch !== workspaceEpoch) return;
    ui.moduleDialogMessage.textContent = [409, 412].includes(error.status)
      ? `${error.message} 当前修改仍保留在编辑器中。` : error.message;
    ui.moduleDialogMessage.hidden = false;
  }
  finally { if (epoch === workspaceEpoch) ui.saveModule.disabled = false; }
}

async function updateAll() {
  try {
    const result = await api('/api/update-all', { method: 'POST' });
    showToast(result.message);
    await loadState(false, false);
    stateEventController.syncActivityPolling?.();
  } catch (error) { showToast(error.message, true); }
}

async function cancelCurrentWork() {
  try { const result = await api('/api/cancel-work', { method: 'POST' }); showToast(result.message); await loadState(false, false); }
  catch (error) { showToast(error.message, true); }
}

async function deleteModule(module) {
  const message = `“${module.name}”会从 Surge Relay 管理列表中移除。`;
  const accepted = await askConfirmation('删除模块？', message, '删除');
  if (!accepted) return;
  try {
    const result = await api(`/api/modules/${module.id}`, { method: 'DELETE' });
    previewController.forgetModule(module.id);
    selectedID = fallbackSelection({ ...state, modules: state.modules.filter(item => item.id !== module.id) });
    showToast(result.message);
    await loadState(false, true);
  }
  catch (error) { showToast(error.message, true); }
}

async function resetArguments(module) {
  try { const result = await api(`/api/modules/${module.id}/arguments`, { method: 'DELETE' }); showToast(result.message); detailController.renderModuleDetail(module, true); }
  catch (error) { showToast(error.message, true); }
}

function createLibrary() {
  const el = id => document.querySelector('#' + id);
  const dialog = el('library');
  if (!dialog) return { filter: rows => rows, sync() {}, clear() {}, resetWorkspace() {} };
  const fields = ['tag', 'format', 'storage', 'state', 'sort'];
  const values = () => Object.fromEntries(fields.map(k => [k, el('lib-' + k).value]));
  const setValues = data => fields.forEach(k => { el('lib-' + k).value = data[k] || ''; });
  let key = '', saved = [], visible = [];
  const status = text => { el('library-status').textContent = text; };
  function persist() {
    try { localStorage.setItem(key, JSON.stringify({ saved, sort: values().sort })); }
    catch { status('浏览器未允许保存偏好，本次会话仍可使用。'); }
  }
  function savedOptions() {
    el('lib-saved').replaceChildren(new Option('选择常用筛选', ''), ...saved.map((item, i) => new Option(item.name, String(i))));
  }
  function sync(reset) {
    if (reset) {
      key = 'relay-library:' + (state.workspace?.id || 'default');
      let data;
      try { data = JSON.parse(localStorage.getItem(key)); } catch {}
      saved = Array.isArray(data?.saved) ? data.saved.filter(item => typeof item?.name === 'string') : [];
      savedOptions(); setValues({ sort: data?.sort });
    }
    const tags = [...new Set([...state.modules.map(m => m.category), ...(state.favoriteCategories || [])].filter(Boolean))].sort((a,b) => a.localeCompare(b, undefined, { numeric: true }));
    for (const id of ['lib-tag', 'tag-original']) {
      const field = el(id), previous = field.value;
      if (JSON.stringify(tags) === field.dataset.tags) continue;
      field.dataset.tags = JSON.stringify(tags);
      field.replaceChildren(new Option(id === 'lib-tag' ? '不限' : '新增标签', ''), ...tags.map(tag => new Option(tag, tag)));
      if (tags.includes(previous)) field.value = previous;
    }
  }
  function filter(rows) {
    const f = values();
    visible = rows.filter(m => (!f.tag || m.category === f.tag) && (!f.format || m.outputFormat === f.format) &&
      (!f.storage || (m.storageTargets || [m.storageLocation]).includes(f.storage)) && (!f.state || m.state === f.state));
    if (f.sort) visible.sort((a,b) => {
      if (f.sort === 'lastUpdatedAt') return (Date.parse(b.lastUpdatedAt) || 0) - (Date.parse(a.lastUpdatedAt) || 0);
      const rank = ['failed', 'never', 'updating', 'current'];
      if (f.sort === 'state') return rank.indexOf(a.state) - rank.indexOf(b.state);
      return String(a[f.sort] || '').localeCompare(b[f.sort] || '', undefined, { numeric: true });
    });
    el('library-open').textContent = f.tag || f.format || f.storage || f.state ? '筛选中 · 批量操作' : '筛选与批量操作';
    return visible;
  }
  function list() {
    el('batch-items').replaceChildren(...visible.map(m => {
      const label = document.createElement('label'), box = document.createElement('input');
      box.type = 'checkbox'; box.value = m.id; label.append(box, m.name); return label;
    }));
    status('当前结果 ' + visible.length + ' 个模块');
  }
  function clear() { setValues({ sort: values().sort }); }
  function refresh() { sidebarController.render(); list(); persist(); }
  el('library-open').onclick = () => { if (state) { sync(false); list(); openDialog(dialog); } };
  el('library-close').onclick = () => closeDialog(dialog);
  for (const field of fields) el('lib-' + field).onchange = refresh;
  el('lib-reset').onclick = () => { clear(); showFailuresOnly = false; sidebarController.setScope('all'); ui.search.value = ''; refresh(); };
  el('lib-save').onclick = () => {
    const name = el('lib-name').value.trim();
    if (!name) return status('请输入筛选名称。');
    saved.push({ ...values(), name, query: ui.search.value, scope: sidebarController.getScope(), failed: showFailuresOnly });
    el('lib-name').value = ''; savedOptions(); status('已保存到此浏览器'); persist();
  };
  el('lib-saved').onchange = event => {
    const item = saved[event.target.value]; if (!item) return;
    setValues(item); ui.search.value = item.query; sidebarController.setScope(item.scope); showFailuresOnly = item.failed; refresh();
  };
  el('lib-remove').onclick = () => {
    const i = el('lib-saved').value; if (!i) return;
    saved.splice(Number(i), 1); savedOptions(); persist();
  };
  el('tag-original').onchange = event => { el('tag-name').value = event.target.value; };
  async function tagChange(remove) {
    const original = el('tag-original').value || null, value = remove ? '' : el('tag-name').value.trim();
    if (remove ? !original : !value) return status('请先选择或输入标签。');
    const epoch = workspaceEpoch;
    if (original && !(await askConfirmation(remove ? '删除标签？' : '重命名标签？', original + (remove ? ' 将从所有模块及关联筛选中移除，保留模块。' : ' → ' + value), '确认'))) return;
    if (epoch !== workspaceEpoch) return;
    try {
      await api('/api/categories', { method: 'POST', json: { original, value } });
      if (epoch !== workspaceEpoch) return;
      if (original) {
        saved = saved.filter(item => !remove || item.tag !== original);
        for (const item of saved) if (item.tag === original) item.tag = value;
        savedOptions(); persist();
      }
      el('tag-name').value = ''; await loadState(false, true);
      if (epoch === workspaceEpoch) { sync(false); refresh(); status('标签已更新'); }
    } catch (error) { if (epoch === workspaceEpoch) status(error.message); }
  }
  el('tag-save').onclick = () => tagChange(false);
  el('tag-delete').onclick = () => tagChange(true);
  el('batch-all').onclick = () => el('batch-items').querySelectorAll('input').forEach(box => { box.checked = true; });
  el('batch-apply').onclick = async () => {
    const epoch = workspaceEpoch;
    const ids = [...el('batch-items').querySelectorAll('input:checked')].map(box => box.value);
    const tag = el('batch-tag').value.trim(), storage = el('batch-storage').value, format = el('batch-format').value, interval = el('batch-interval').value;
    const edit = {}, summary = [];
    if (tag || el('batch-clear').checked) { edit.category = el('batch-clear').checked ? '' : tag; summary.push(edit.category ? '标签改为 ' + tag : '清除标签'); }
    if (storage) { edit.targets = storage === 'both' ? ['local','gitHub'] : [storage]; summary.push(el('batch-storage').selectedOptions[0].text); }
    if (format) { edit.format = format; summary.push(el('batch-format').selectedOptions[0].text); }
    if (interval) { edit.interval = Number(interval); summary.push(el('batch-interval').selectedOptions[0].text); }
    if (!ids.length || !summary.length) return status('请选择模块并指定要修改的项目。');
    if (!await askConfirmation('修改 ' + ids.length + ' 个模块？', summary.join(' · '), '确认修改') || epoch !== workspaceEpoch) return;
    try {
      const result = await api('/api/modules/batch', { method: 'POST', json: { ids, edit } });
      if (epoch !== workspaceEpoch) return;
      resetBatch(); await closeDialog(dialog); showToast(result.message); await loadState(false, true);
    } catch (error) { if (epoch === workspaceEpoch) status(error.message); }
  };
  function resetBatch() {
    el('batch-clear').checked = false;
    for (const k of ['batch-format','batch-storage','batch-interval','batch-tag','tag-name','tag-original','lib-name']) el(k).value = '';
    el('batch-items').replaceChildren();
  }
  return { sync, filter, clear, resetWorkspace() {
    dialog.close(); el('leave-dialog').close(); resetBatch(); visible = []; saved = []; savedOptions(); clear();
  } };
}

function editorDirty() {
  return ui.moduleDialog.open && editorBaseline && JSON.stringify(moduleEditor.collectModuleFields()) !== editorBaseline;
}
function decideLeave(action) {
  const dialog = document.querySelector('#leave-dialog');
  if (!dialog || dialog.open) return;
  const epoch = workspaceEpoch;
  dialog.onclick = event => {
    if (!event.target.value) return;
    dialog.close();
    if (epoch === workspaceEpoch) action(event.target.value);
  };
  openDialog(dialog);
}
function requestCloseEditor() {
  if (!editorDirty()) return closeDialog(ui.moduleDialog);
  decideLeave(choice => {
    if (choice === 'discard') closeDialog(ui.moduleDialog);
    if (choice === 'save') ui.moduleForm.requestSubmit();
  });
}
function guardPreview(action) {
  if (detailController.getTab() !== 'preview' || previewController.text === previewController.savedText || !document.querySelector('#leave-dialog')) return false;
  const epoch = workspaceEpoch, module = state?.modules.find(item => item.id === selectedID);
  if (!module) return false;
  decideLeave(async choice => {
    if (choice === 'discard') await previewController.discardDraft(true);
    else if (choice === 'save') await previewController.savePreview(module);
    else return;
    if (epoch === workspaceEpoch && module.id === selectedID && previewController.text === previewController.savedText) action();
  });
  return true;
}
function showDuplicate() {
  const box = document.querySelector('#duplicate-hint'); if (!box) return;
  const url = value => { try { const u = new URL(value); u.hash = ''; return u.href; } catch { return ''; } };
  const source = url(ui.moduleForm.elements.sourceURL.value);
  const path = ui.outputPathPreview.textContent.toLowerCase();
  const match = !editingID && source && state?.modules.find(m => [m.sourceURL, m.updateSourceURL].some(s => url(s) === source) || m.publishedRelativePath?.toLowerCase() === path);
  box.hidden = !match;
  if (!match) return;
  box.querySelector('p').textContent = '来源或路径与“' + match.name + '”重复。同一来源可选择其他输出客户端，重名文件会自动编号。';
  async function openExisting(edit) {
    const epoch = workspaceEpoch;
    const label = edit ? '编辑' : '查看';
    if (editorDirty() && !await askConfirmation('放弃草稿并' + label + '已有模块？', match.name, '放弃并' + label)) return;
    if (epoch !== workspaceEpoch || !ui.moduleDialog.open) return;
    await closeDialog(ui.moduleDialog);
    if (epoch !== workspaceEpoch) return;
    const existing = state.modules.find(item => item.id === match.id);
    if (!existing) return showToast('已有模块已移除。', true);
    if (edit) openEditor(existing);
    else selectItem(existing.id);
  }
  document.querySelector('#duplicate-view').onclick = () => openExisting(false);
  document.querySelector('#duplicate-edit').onclick = () => openExisting(true);
  document.querySelector('#duplicate-continue').onclick = () => { box.hidden = true; ui.moduleForm.elements.outputFormat.focus(); };
}
