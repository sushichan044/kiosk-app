(() => {
    const notifyFailure = () => window.webkit.messageHandlers.pageFailure.postMessage(null);
    const addListener = EventTarget.prototype.addEventListener;
    const isServerError = (status) => status >= 500 && status <= 599;

    window.WebSocket = new Proxy(window.WebSocket, {
        construct(target, args, newTarget) {
            const socket = Reflect.construct(target, args, newTarget);
            addListener.call(socket, "close", notifyFailure, { once: true });
            return socket;
        },
    });

    const fetch = window.fetch;
    window.fetch = async function (...args) {
        const response = await fetch.apply(this, args);
        if (isServerError(response.status)) notifyFailure();
        return response;
    };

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
    const replaceState = History.prototype.replaceState;
    addListener.call(window, "hashchange", (event) => {
        if (location.href === initialURL) return;
        replaceState.call(history, history.state, initialURL);
        event.stopImmediatePropagation();
    }, true);

    for (const method of ["pushState", "replaceState"]) {
        const original = History.prototype[method];
        History.prototype[method] = function (state, title, url) {
            if (url != null && new URL(url, document.baseURI).href !== location.href) return;
            return original.call(this, state, title, url);
        };
    }
})();
