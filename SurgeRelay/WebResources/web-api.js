(function installSurgeRelayWebAPI(global) {
  function createAPIClient(dependencies = {}) {
    const fetchImpl = dependencies.fetch || global.fetch;
    const HeadersImpl = dependencies.Headers || global.Headers;
    const locationRef = dependencies.location || global.location;
    const historyRef = dependencies.history || global.history;
    const promptImpl = dependencies.prompt || (message => global.prompt?.(message));
    let accessToken = String(dependencies.accessToken || '').trim();

    function initializeAccessToken() {
      if (!locationRef?.href) return accessToken;
      const url = new URL(locationRef.href);
      const token = url.searchParams.get('token') || '';
      accessToken = token.trim();
      if (token) {
        url.searchParams.delete('token');
        historyRef?.replaceState?.(historyRef.state, '', url);
      }
      return accessToken;
    }

    function storeAccessToken(token) {
      accessToken = String(token || '').trim();
      return accessToken;
    }

    async function promptForAccessToken() {
      const token = promptImpl('请输入 Web 管理访问令牌');
      if (!token) return false;
      storeAccessToken(token);
      return true;
    }

    async function establishSession() {
      if (!accessToken) return;
      await request('/api/session', { method: 'POST', includeAccessToken: true });
    }

    async function request(path, options = {}, retrying = false) {
      const headers = new HeadersImpl(options.headers || {});
      let body = options.body;
      if (options.json !== undefined) {
        headers.set('Content-Type', 'application/json');
        body = JSON.stringify(options.json);
      }
      if (options.includeAccessToken && accessToken) {
        headers.set('Authorization', `Bearer ${accessToken}`);
      }
      const response = await fetchImpl(path, {
        method: options.method || 'GET',
        headers,
        body,
        credentials: 'same-origin'
      });
      if (response.status === 401 && !retrying && await promptForAccessToken()) {
        if (path !== '/api/session') {
          await establishSession();
        }
        return request(path, options, true);
      }
      if (!response.ok) {
        let message = `请求失败（${response.status}）`;
        let payload = null;
        try {
          payload = await response.json();
          const guidance = [
            payload?.message,
            payload?.field ? `字段：${payload.field}` : null,
            payload?.expected ? `期望：${payload.expected}` : null,
            payload?.hint && payload.hint !== payload?.message ? payload.hint : null
          ].filter(Boolean);
          if (guidance.length) message = guidance.join('\n');
        } catch (_) {}
        const error = new Error(message);
        error.status = response.status;
        if (payload?.code) error.code = payload.code;
        if (payload?.field) error.field = payload.field;
        if (payload?.hint) error.hint = payload.hint;
        if (payload?.expected) error.expected = payload.expected;
        throw error;
      }
      const contentType = response.headers.get('content-type') || '';
      const result = await (contentType.includes('application/json') ? response.json() : response.text());
      return options.withResponseMetadata ? { body: result, etag: response.headers.get('etag') } : result;
    }

    return {
      initializeAccessToken,
      storeAccessToken,
      promptForAccessToken,
      establishSession,
      request,
      get accessToken() {
        return accessToken;
      }
    };
  }

  global.SurgeRelayWebAPI = { createAPIClient };
})(globalThis);
