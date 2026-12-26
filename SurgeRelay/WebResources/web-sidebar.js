(function installSurgeRelayWebSidebar(global) {
  const logic = global.SurgeRelayWebLogic;
  if (!logic) throw new Error('web-logic.js must load before web-sidebar.js');
  const markup = global.SurgeRelayWebMarkup;
  if (!markup) throw new Error('web-markup.js must load before web-sidebar.js');

  function createSidebarController(options = {}) {
    const { ui } = options;
    const getState = options.getState || (() => null);
    const getSelectedID = options.getSelectedID || (() => null);
    const getFailuresOnly = options.getFailuresOnly || (() => false);
    const setFailuresOnly = options.setFailuresOnly || (() => {});
    const documentRef = options.document || global.document;
    const selectItem = options.selectItem || (() => {});
    let scope = 'all';
    let visibleIDs = [];
    let renderedRows = new Map();
    let rowElements = new Map();
    let previousSelection = null;

    function render() {
      const state = getState();
      if (!state) return;
      const query = ui.search.value.trim();
      if (ui.clearSearch) ui.clearSearch.hidden = !ui.search.value;
      const filterState = logic.sidebarFailureFilterState(state.modules, getFailuresOnly());
      setFailuresOnly(filterState.failuresOnly);
      const scoped = scope !== 'all';
      ui.filterRow.hidden = !filterState.isVisible && !scoped;
      if (ui.scopeFilter) {
        ui.scopeFilter.hidden = !scoped;
        const label = scope === 'local' ? '本地模块' : '可更新';
        ui.scopeFilter.querySelector('span').textContent = label;
        ui.scopeFilter.setAttribute('aria-label', '清除筛选，' + label);
      }
      ui.failureFilter.hidden = !filterState.isVisible;
      ui.failureFilter.setAttribute('aria-pressed', filterState.failuresOnly ? 'true' : 'false');
      const failureFilterLabel = ui.failureFilter.querySelector('span:last-child');
      if (failureFilterLabel) failureFilterLabel.textContent = filterState.label;
      const filtered = logic.sidebarModules(state.modules, {
        query, scope,
        failuresOnly: filterState.failuresOnly
      });
      const modules = options.filterLibrary?.(filtered) ?? filtered;
      const selectedID = getSelectedID();
      const count = documentRef?.querySelector?.('#module-count');
      const resultCount = query || scoped || filterState.failuresOnly || modules.length !== filtered.length ? `${modules.length} / ${state.modules.length}` : String(modules.length);
      if (count) count.textContent = resultCount;
      if (ui.searchStatus) {
        const message = query || scoped || filterState.failuresOnly || modules.length !== filtered.length ? `找到 ${modules.length} 个模块，共 ${state.modules.length} 个` : '';
        if (ui.searchStatus.textContent !== message) ui.searchStatus.textContent = message;
      }
      for (const [element, id] of [[ui.overview, 'overview'], [ui.history, 'activity'], [ui.tools, 'tools']]) {
        element?.classList.toggle('selected', selectedID === id);
        element?.setAttribute('aria-current', selectedID === id ? 'page' : 'false');
      }
      const emptyText = scoped && !query ? "没有符合筛选的模块" : logic.sidebarEmptyText({ query, failuresOnly: filterState.failuresOnly });
      const nextIDs = modules.map(module => module.id);
      const focused = documentRef?.activeElement;
      const focusedRow = focused?.closest?.('.module-row');
      const focusedID = focusedRow?.dataset.id;
      const context = {};
      const nextRows = new Map(modules.map(module => [module.id, markup.moduleRowMarkup(module, context)]));
      let rebuild = !nextIDs.length || nextIDs.length !== visibleIDs.length || nextIDs.some((id, index) => id !== visibleIDs[index]);
      if (!rebuild) {
        for (const module of modules) {
          if (nextRows.get(module.id) === renderedRows.get(module.id)) continue;
          const row = rowElements.get(module.id);
          if (!row) { rebuild = true; break; }
          row.outerHTML = markup.moduleRowMarkup(module, { ...context, selectedID });
          rowElements.set(module.id, ui.list.querySelector(`.module-row[data-id="${module.id}"]`));
        }
      }
      if (rebuild) {
        const html = modules.length
          ? modules.map(module => markup.moduleRowMarkup(module, { ...context, selectedID })).join('')
          : markup.emptyStateMarkup('magnifyingglass', emptyText);
        if (ui.list.innerHTML !== html) ui.list.innerHTML = html;
        rowElements = new Map([...ui.list.querySelectorAll('.module-row')].map(row => [row.dataset.id, row]));
      }
      for (const id of new Set([previousSelection, selectedID])) {
        const row = rowElements.get(id);
        row?.classList.toggle('selected', id === selectedID);
        row?.querySelector('.module-open')?.setAttribute('aria-current', id === selectedID ? 'page' : 'false');
      }
      if (focusedID && documentRef.activeElement !== focused) {
        const replacement = rowElements.get(focusedID);
        const target = '.module-open';
        (replacement?.querySelector(target) || ui.search).focus?.({ preventScroll: true });
      }
      visibleIDs = nextIDs;
      renderedRows = nextRows;
      previousSelection = selectedID;
    }

    function setScope(value) {
      scope = value;
      setFailuresOnly(false);
    }

    function toggleFailuresOnly() {
      scope = 'all';
      setFailuresOnly(!getFailuresOnly());
      render();
    }

    function clearSearch() {
      ui.search.value = '';
      render();
      ui.search.focus();
    }

    function focusRow(index) {
      const row = rowElements.get(visibleIDs[index]);
      const button = row?.querySelector('.module-open');
      button?.focus({ preventScroll: true });
      row?.scrollIntoView?.({ block: 'nearest' });
    }

    function handleSearchKeydown(event) {
      if (event.isComposing || event.altKey || event.metaKey || event.ctrlKey) return;
      if (event.key === 'Escape' && ui.search.value) { event.preventDefault(); clearSearch(); }
      if (!visibleIDs.length) return;
      if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
        event.preventDefault();
        focusRow(event.key === 'ArrowDown' ? 0 : visibleIDs.length - 1);
      }
      if (event.key === 'Enter') { event.preventDefault(); selectItem(visibleIDs[0]); }
    }

    function handleListKeydown(event) {
      if (event.isComposing || event.altKey || event.metaKey || event.ctrlKey || event.target.closest('.module-toggle')) return;
      const id = event.target.closest('.module-row')?.dataset.id;
      const index = visibleIDs.indexOf(id);
      if (index < 0) return;
      const target = { ArrowDown: Math.min(index + 1, visibleIDs.length - 1), ArrowUp: Math.max(index - 1, 0), Home: 0, End: visibleIDs.length - 1 }[event.key];
      if (target !== undefined) { event.preventDefault(); focusRow(target); }
      if (event.key === 'Escape') { event.preventDefault(); ui.search.focus(); ui.search.select(); }
    }

    function resetWorkspace() {
      scope = 'all';
      visibleIDs = []; renderedRows.clear(); rowElements.clear(); previousSelection = null;
    }

    return {
      resetWorkspace,
      render,
      setScope,
      getScope: () => scope,
      toggleFailuresOnly,
      clearSearch,
      handleSearchKeydown,
      handleListKeydown
    };
  }

  global.SurgeRelayWebSidebar = {
    createSidebarController
  };
})(this);
