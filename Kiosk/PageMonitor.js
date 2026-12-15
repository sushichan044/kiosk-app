(() => {
  /**
   * @type {Window & {
   *   webkit: {
   *     messageHandlers: {
   *       pageFailure: { postMessage: (message: null) => void };
   *       pageRecovery: { postMessage: (message: null) => void };
   *     };
   *   };
   * }}
   */
  const webKitWindow = window;

  const notifyFailure = () => webKitWindow.webkit.messageHandlers.pageFailure.postMessage(null);
  const notifyRecovery = () => webKitWindow.webkit.messageHandlers.pageRecovery.postMessage(null);

  // The original method is invoked with an explicit receiver via call.
  // oxlint-disable-next-line typescript/unbound-method
  const addListener = EventTarget.prototype.addEventListener;

  /**
   * @param {number} status @returns {boolean}
   */
  const isServerError = (status) => status >= 500 && status <= 599;

  /**
   * @type {Set<string>}
   */
  const disconnectedSockets = new Set();

  window.WebSocket = new Proxy(window.WebSocket, {
    construct(target, args, newTarget) {
      const socket = Reflect.construct(target, args, newTarget);
      addListener.call(
        socket,
        "open",
        () => {
          if (disconnectedSockets.delete(socket.url) && disconnectedSockets.size === 0)
            notifyRecovery();
        },
        { once: true },
      );
      addListener.call(
        socket,
        "close",
        () => {
          disconnectedSockets.add(socket.url);
          notifyFailure();
        },
        { once: true },
      );
      return socket;
    },
  });

  const fetch = window.fetch;
  window.fetch = async function (...args) {
    const response = await fetch.apply(this, args);
    if (isServerError(response.status)) notifyFailure();
    return response;
  };

  // Preserve the original method before replacing it; apply supplies its receiver.
  // oxlint-disable-next-line typescript/unbound-method
  const send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function (...args) {
    const onLoad = () => {
      if (isServerError(this.status)) notifyFailure();
    };
    addListener.call(this, "loadend", onLoad, { once: true });
    try {
      return send.apply(this, args);
    } catch (error) {
      this.removeEventListener("loadend", onLoad);
      throw error;
    }
  };

  // Same-document history changes do not always reach WKNavigationDelegate.
  const initialURL = location.href;
  // The original method is invoked with history as its receiver.
  // oxlint-disable-next-line typescript/unbound-method
  const replaceState = History.prototype.replaceState;
  addListener.call(
    window,
    "hashchange",
    (event) => {
      if (location.href === initialURL) return;
      replaceState.call(history, history.state, initialURL);
      event.stopImmediatePropagation();
    },
    true,
  );

  for (const method of /**
   * @type {const}
   */ (["pushState", "replaceState"])) {
    const original = History.prototype[method];
    /**
     * @type {History["pushState"]}
     */
    History.prototype[method] = function (state, title, url) {
      if (url != null && new URL(url, document.baseURI).href !== location.href) return;
      return original.call(this, state, title, url);
    };
  }
})();
