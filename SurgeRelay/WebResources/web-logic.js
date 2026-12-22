(function installSurgeRelayWebLogic(global) {
  function failureSummary(message, maxLength = 42) {
    const firstLine = String(message || '').split(/\r?\n/)[0]?.replace(/\s+/g, ' ').trim() || '';
    if (firstLine.length <= maxLength) return firstLine;
    return `${firstLine.slice(0, Math.max(1, maxLength - 1))}…`;
  }

  function refreshIntervalTitle(minutes) {
    if (minutes == null) return '继承全局';
    if (!Number.isInteger(minutes) || minutes < 0 || minutes > 10080) return '现有策略（未识别）';
    return minutes === 0 ? '仅手动刷新' : `每 ${minutes} 分钟`;
  }

  function serverCooldownRemaining(module, now = Date.now()) {
    const deadline = module?.serverRetryAfter ? new Date(module.serverRetryAfter).valueOf() : NaN;
    return Number.isFinite(deadline) ? Math.max(0, deadline - now) : 0;
  }

  function moduleListSignature(module) {
    return JSON.stringify([
      module.id, module.name, module.isUpdateable, module.sourceURL, module.initialSourceURL, module.updateSourceURL,
      module.sourceFormatTitle, module.outputFormat, module.outputFormatTitle, module.category, module.outputFileName, module.outputFolder, module.publishedRelativePath,
      module.storageLocation, module.storageLocationTitle, module.storageLocationDetail, module.initialSourceTitle,
      module.storageTargets, module.hasOverrideConflict, module.hasSyncConflict, module.syncConflictLocalUpdatedAt, module.syncConflictGitHubUpdatedAt,
      module.relationshipSummary, module.localStorageRelativePath,
      module.iconURL, module.customIconURL,
      module.state, module.stateTitle, module.localOutputError, module.lastError, module.lastUpdatedAt, module.sourceCheckedAt,
      module.contentHash, module.sourceContentHash, module.sourceETag, module.sourceLastModified,
      module.conversionEngineRevision, module.refreshIntervalMinutes, module.nextRetryAt, module.serverRetryAfter, module.consecutiveFailureCount
    ].map(value => String(value ?? '')));
  }

  function sidebarListSignature(snapshot) {
    return JSON.stringify([
      (snapshot?.modules || []).map(moduleListSignature)
    ]);
  }

  function metadataRowPresenceChanged(previousModule, nextModule) {
    if (!previousModule || !nextModule) return false;
    const fields = ['name', 'sourceURL', 'initialSourceURL', 'updateSourceURL', 'outputFileName', 'publishedRelativePath',
      'outputFormat', 'outputFormatTitle', 'category', 'outputFolder', 'iconURL', 'customIconURL', 'advancedSummary', 'hasOverrideConflict',
      'localOutputError', 'hasSyncConflict', 'syncConflictLocalUpdatedAt', 'syncConflictGitHubUpdatedAt', 'refreshIntervalMinutes', 'nextRetryAt', 'serverRetryAfter', 'consecutiveFailureCount'];
    return fields.some(key => previousModule[key] !== nextModule[key]) ||
      Boolean(previousModule.contentHash) !== Boolean(nextModule.contentHash) ||
      Boolean(previousModule.sourceContentHash) !== Boolean(nextModule.sourceContentHash) ||
      Boolean(previousModule.sourceETag) !== Boolean(nextModule.sourceETag) ||
      Boolean(previousModule.sourceLastModified) !== Boolean(nextModule.sourceLastModified) ||
      previousModule.storageLocation !== nextModule.storageLocation ||
      previousModule.storageLocationDetail !== nextModule.storageLocationDetail ||
      previousModule.initialSourceTitle !== nextModule.initialSourceTitle ||
      previousModule.localStorageRelativePath !== nextModule.localStorageRelativePath ||
      previousModule.lastError !== nextModule.lastError;
  }

  function moduleSubtitle(module) {
    if (module.localOutputError) return `本地输出需要处理 · ${module.publishedRelativePath || module.outputFileName}`;
    const parts = module.state === 'failed' && failureSummary(module.lastError)
      ? [`更新失败：${failureSummary(module.lastError)}`]
      : [module.relationshipSummary || module.sourceFormatTitle || '模块'];
    if (module.category) parts.push(module.category);
    if (module.outputFormatTitle) parts.push(module.outputFormatTitle);
    if (module.outputFolder) parts.push(folderTitle(module.outputFolder));
    return [...new Set(parts)].join(' · ');
  }

  function moduleStatusTitle(module) {
    if (module.localOutputError) return `本地输出失败：${failureSummary(module.localOutputError)}`;
    const stateTitle = module.stateTitle || '状态未知';
    const summary = module.state === 'failed' ? failureSummary(module.lastError) : '';
    return summary ? `${stateTitle}：${summary}` : stateTitle;
  }

  function moduleSearchText(module) {
    return [
      module.name,
      module.sourceURL,
      module.initialSourceURL,
      module.updateSourceURL,
      module.sourceFormatTitle,
      module.outputFormatTitle,
      module.initialSourceTitle,
      module.storageLocationTitle,
      module.storageLocationDetail,
      module.relationshipSummary,
      module.outputFileName,
      module.publishedRelativePath,
      module.category,
      module.outputFolder,
      module.iconURL,
      module.customIconURL,
      module.stateTitle,
      module.sourceContentHash,
      module.sourceETag,
      module.sourceLastModified,
      module.localOutputError,
      module.lastError,
      '独立模块'
    ].map(value => String(value ?? '')).join('\n').toLocaleLowerCase();
  }

  function moduleMatchesSearch(module, query) {
    const normalizedQuery = String(query || '').trim().toLocaleLowerCase();
    return !normalizedQuery || moduleSearchText(module).includes(normalizedQuery);
  }

  function failedModuleCount(modules) {
    return (modules || []).filter(isFailedModule).length;
  }

  function sidebarFailureFilterState(modules, requestedFailuresOnly) {
    const failedCount = failedModuleCount(modules);
    return {
      failedCount,
      failuresOnly: failedCount > 0 && Boolean(requestedFailuresOnly),
      isVisible: failedCount > 0,
      label: `待处理 ${failedCount}`
    };
  }

  function matchesScope(module, scope) {
    if (scope === 'local') return (module.storageTargets || [module.storageLocation]).includes('local');
    if (scope === 'updateable') {
      if (typeof module.isUpdateable === 'boolean') return module.isUpdateable;
      const source = module.updateSourceURL || module.initialSourceURL || module.sourceURL || '';
      return /^file:/i.test(source) || isValidHTTPURL(source);
    }
    return true;
  }

  function sidebarModules(modules, options = {}) {
    const failuresOnly = Boolean(options.failuresOnly);
    return (modules || []).filter(module =>
      matchesScope(module, options.scope) && (!failuresOnly || isFailedModule(module)) &&
      moduleMatchesSearch(module, options.query)
    );
  }

  function sidebarEmptyText(options = {}) {
    const hasQuery = String(options.query || '').trim().length > 0;
    if (hasQuery) return '没有搜索结果';
    return options.failuresOnly ? '没有更新失败的模块' : '还没有模块';
  }

  function activeStageSummary(stages = []) {
    const labels = { download: '下载', conversion: '转换', cache: '缓存', publish: '发布' };
    const modules = new Map();
    for (const item of Array.isArray(stages) ? stages : []) {
      if (!labels[item.stage]) continue;
      const key = item.moduleID || item.moduleName;
      if (!modules.has(key) && modules.size >= 4) continue;
      modules.set(key, item);
    }
    const counts = {};
    for (const item of modules.values()) counts[item.stage] = (counts[item.stage] || 0) + 1;
    return {
      text: Object.entries(labels).filter(([stage]) => counts[stage]).map(([stage, label]) => `${label} ${counts[stage]}`).join(' · '),
      title: [...modules.values()].map(item => `${item.moduleName || '模块'}：${labels[item.stage]}${item.detail ? ` · ${item.detail}` : ''}`).join('\n')
    };
  }

  function activityPresentation(activity = {}, context = {}) {
    const formatAutomaticPublish = context.formatAutomaticPublish || (value => String(value || ''));
    const autoPublishText = activity.automaticPublishRunsAt
      ? ` · 自动发布 ${formatAutomaticPublish(activity.automaticPublishRunsAt)}`
      : '';
    const canStartUpdate = activity.canStartUpdate !== false;
    const updateBlockedReason = activity.updateBlockedReason || '当前无法开始更新';
    const title = activity.title || '';
    const status = activity.status || (title ? `${title}任务进行中` : '准备就绪');
    const activityText = title && activity.kind !== 'idle' && status !== title
      ? `${title} · ${status}`
      : status;
    const rawProgress = Number(activity.progress);
    const progressPercent = activity.isWorking && Number.isFinite(rawProgress)
      ? Math.min(100, Math.max(0, Math.round(rawProgress * 100)))
      : null;
    const completedCount = activity.completedCount ?? null;
    const totalCount = activity.totalCount ?? null;
    const progressCountText = progressPercent !== null && completedCount != null && totalCount != null
      ? `${completedCount}/${totalCount}`
      : null;
    const showCancel = activity.canCancel === true && activity.kind !== 'idle';
    const canCancel = showCancel && activity.cancellationRequested !== true;
    return {
      statusText: `${activityText}${autoPublishText}`,
      refreshDisabled: !canStartUpdate,
      refreshTitle: canStartUpdate ? '更新全部' : updateBlockedReason,
      refreshAriaLabel: canStartUpdate ? '更新全部' : `无法更新：${updateBlockedReason}`,
      showCancel,
      canCancel,
      cancelLabel: activity.cancellationRequested ? '正在取消' : '取消',
      progressPercent,
      progressCountText,
      progressVisible: progressPercent !== null,
      progressWidth: progressPercent === null ? '0%' : `${progressPercent}%`
    };
  }

  function isFailedModule(module) {
    return module?.state === 'failed' || Boolean(module?.localOutputError || module?.hasOverrideConflict || module?.hasSyncConflict);
  }

  function folderTitle(folder) {
    return folder ? folder : '根目录';
  }

  function publishedRelativePathForDraft(draft) {
    const folder = normalizeFolder(draft.outputFolder);
    const fileName = normalizedOutputFileName(draft);
    return [folder, fileName].filter(Boolean).join('/');
  }

  function outputPathNotice(path, context = {}) {
    if (['local', 'both'].includes(context.storageLocation) && context.publishToLocal !== false && context.clientLocalPublishingEnabled === false) {
      const github = context.storageLocation === 'both' && context.publishToGitHub === false ? 'GitHub 发布也尚未开启。' : '';
      return { message: `${context.localClientTitle || '该客户端'} 本地存储尚未开启，请在发布设置中启用并选择目录。${github}`, warning: true };
    }
    if (context.storageLocation === 'both') {
      const disabled = [];
      if (context.publishToLocal === false) disabled.push('本地');
      if (context.publishToGitHub === false) disabled.push('GitHub');
      if (disabled.length) return { message: `该模块设为双目标存放，但全局发布到${disabled.join('、')}尚未开启；暂不会向这些目标发布独立文件。`, warning: true };
    }
    if (context.storageLocation === 'local' && context.publishToLocal === false) {
      return { message: '该模块设为本地存放，但全局“发布到本地”尚未开启；保存后暂不会生成独立文件。', warning: true };
    }
    if (context.storageLocation === 'gitHub' && context.publishToGitHub === false) {
      return { message: '该模块设为 GitHub 存放，但全局“发布到 GitHub”尚未开启；保存后暂不会发布独立文件。', warning: true };
    }
    const normalizedPath = String(path || '').toLowerCase();
    const editingID = context.editingID ?? null;
    const owner = (context.modules || []).find(module =>
      module.id !== editingID && String(module.publishedRelativePath || '').toLowerCase() === normalizedPath
    );
    if (owner) {
      return { message: `该路径已被“${owner.name}”使用，保存时会自动加编号避免覆盖。`, warning: true };
    }
    return null;
  }

  function isValidHTTPURL(value) {
    try {
      const url = new URL(value);
      return (url.protocol === 'http:' || url.protocol === 'https:') && Boolean(url.hostname);
    } catch {
      return false;
    }
  }

  function isNativeSurgeSource(sourceFormat, sourceURL) {
    const format = String(sourceFormat || 'automatic');
    const normalizedURL = String(sourceURL || '').trim().toLowerCase();
    return format === 'surge' ||
      (format === 'automatic' && (normalizedURL.endsWith('.sgmodule') || normalizedURL.includes('/surge/')));
  }

  function isNativeModuleSource(sourceFormat, sourceURL, outputFormat = 'surge') {
    let format = String(sourceFormat || 'automatic');
    let path = '';
    try { path = new URL(String(sourceURL || '').trim()).pathname.toLowerCase(); } catch (_) { return false; }
    if (/\.(sgmodule|module)$/.test(path)) format = 'surge';
    else if (/\.(plugin|lpx)$/.test(path)) format = 'loon';
    else if (format === 'automatic') {
      if (path.includes('/loon/')) format = 'loon';
      else if (/\/(surge|sgmodule)\//.test(path)) format = 'surge';
      else if (/\/(quantumultx|quantumult-x|qx)\//.test(path)) format = 'quantumultX';
      else return false;
    }
    return format === 'surge' ? ['surge', 'egern', 'shadowrocket'].includes(outputFormat)
      : format === outputFormat;
  }

  function validateModuleEditorFields(fields = {}) {
    if (fields.refreshIntervalMinutes != null && (!Number.isInteger(fields.refreshIntervalMinutes) || fields.refreshIntervalMinutes < 0 || fields.refreshIntervalMinutes > 10080)) {
      return { field: 'customRefreshIntervalMinutes', message: '刷新间隔必须为 1–10080 的整数分钟；仅手动刷新请选择对应选项。' };
    }
    const iconURL = String(fields.iconURL || '').trim();
    if (iconURL && !isValidHTTPURL(iconURL)) {
      return {
        field: 'iconURL',
        message: '图标 URL 仅支持完整的 HTTP 或 HTTPS 地址。'
      };
    }
    return null;
  }

  function moduleEditorPayload(fields = {}, context = {}) {
    const existingModule = context.existingModule || {};
    return {
      ...(Object.prototype.hasOwnProperty.call(fields, 'refreshIntervalMinutes') ? { refreshIntervalMinutes: fields.refreshIntervalMinutes } : {}),
      name: String(fields.name || '').trim(),
      sourceURL: String(fields.sourceURL || '').trim(),
      sourceFormat: String(fields.sourceFormat || 'automatic'),
      outputFormat: String(fields.outputFormat || 'surge'),
      storageLocation: fields.storageLocation === 'both' ? 'local' : String(fields.storageLocation || 'gitHub'),
      storageTargets: fields.storageTargets || (fields.storageLocation === 'both' ? ['local', 'gitHub'] : [String(fields.storageLocation || 'gitHub')]),
      category: String(fields.category || '').trim(),
      iconURL: String(fields.iconURL || '').trim(),
      outputFolder: String(fields.outputFolder || ''),
      outputFileName: String(fields.outputFileName || '').trim(),
      scriptHubOptions: fields.scriptHubOptions || {}
    };
  }

  function normalizedOutputFileName(draft) {
    const sourceURL = String(draft.sourceURL || '');
    const explicit = String(draft.outputFileName || '').trim();
    const displayName = String(draft.name || '').trim();
    const preferred = explicit || displayName || suggestedNameFromSource(sourceURL);
    const preservesName = isFileSource(sourceURL) || (draft.storageLocation === 'local' || draft.storageLocation === 'both' || draft.storageTargets?.includes('local'));
    const base = preservesName ? existingFileBaseName(preferred) : baseName(preferred);
    const format = global.SurgeRelayWebOptions.outputFormats.find(item => item.id === (draft.outputFormat || 'surge'));
    const existingExtension = preferred.match(/\.(module|lpx)$/i)?.[1].toLowerCase();
    const preservesExtension = preservesName && ((['surge', 'egern', 'shadowrocket'].includes(format?.id) && existingExtension === 'module') || (format?.id === 'loon' && existingExtension === 'lpx'));
    return `${base || 'Untitled'}.${preservesExtension ? existingExtension : format?.fileExtension || 'sgmodule'}`;
  }

  function suggestedNameFromSource(sourceURL) {
    try {
      const url = new URL(sourceURL);
      const last = decodeURIComponent(url.pathname.split('/').filter(Boolean).pop() || '');
      return baseName(last);
    } catch {
      return '';
    }
  }

  function normalizeFolder(value) {
    return String(value || '')
      .replaceAll('\\', '/')
      .split('/')
      .map(part => part.trim())
      .filter(part => part && part !== '.' && part !== '..')
      .join('/');
  }

  function isFileSource(sourceURL) {
    try { return new URL(sourceURL).protocol === 'file:'; }
    catch { return false; }
  }

  function sgmoduleName(value) {
    const base = baseName(value);
    return `${base || 'Untitled'}.sgmodule`;
  }

  function existingSgmoduleName(value) {
    const base = existingFileBaseName(value);
    return `${base || 'Untitled'}.sgmodule`;
  }

  function baseName(value) {
    return String(value || '')
      .trim()
      .replace(/\.(sgmodule|module|plugin|lpx|conf|stoverride|yaml|yml)$/i, '')
      .replace(/[\/\\:*?"<>|]+/g, '-')
      .replace(/\s+/g, '-')
      .replace(/^[.\-\s]+|[.\-\s]+$/g, '');
  }

  function existingFileBaseName(value) {
    const fileName = String(value || '').trim().replaceAll('\\', '/').split('/').pop() || '';
    return fileName
      .replace(/\.(sgmodule|module|plugin|lpx|conf|stoverride|yaml|yml)$/i, '')
      .replace(/[:*?"<>|]+/g, '-')
      .replace(/^[.\s]+|[.\s]+$/g, '');
  }

  global.SurgeRelayWebLogic = {
    refreshIntervalTitle, serverCooldownRemaining,
    failureSummary,
    moduleListSignature,
    sidebarListSignature,
    metadataRowPresenceChanged,
    moduleSubtitle,
    moduleStatusTitle,
    moduleSearchText,
    moduleMatchesSearch,
    failedModuleCount,
    isFailedModule,
    sidebarFailureFilterState,
    matchesScope,
    sidebarModules,
    sidebarEmptyText,
    activeStageSummary, activityPresentation,
    folderTitle,
    publishedRelativePathForDraft,
    outputPathNotice,
    isValidHTTPURL,
    isNativeSurgeSource,
    isNativeModuleSource,
    validateModuleEditorFields,
    moduleEditorPayload,
    normalizedOutputFileName,
    suggestedNameFromSource,
    normalizeFolder,
    isFileSource,
    sgmoduleName,
    existingSgmoduleName,
    baseName,
    existingFileBaseName
  };
})(globalThis);
