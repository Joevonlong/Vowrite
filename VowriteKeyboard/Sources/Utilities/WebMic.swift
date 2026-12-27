// Adapted from https://github.com/stephancill/ios-keyboard-dictation
// MIT License, Copyright (c) 2026 Stephan Cilliers. Full text: VowriteKeyboard/THIRD_PARTY_LICENSES.txt
import AVFoundation
import UIKit
import WebKit

/// iOS gives a keyboard no microphone of its own, but WebKit records on its behalf.
/// One hidden page per recording: `open` starts the microphone, `close` stops it and
/// removes the page. The page is a fixed string, loads nothing and cannot use the network.
@MainActor final class WebMic: NSObject, DirectMic, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
    var onAudio: ((Data, Double) -> Void)?
    var onFailure: (() -> Void)?

    private weak var host: UIView?
    private var web: WKWebView?
    private var loaded = false
    private var interruption: NSObjectProtocol?
    private static let channel = "mic"
    // Never requested. getUserMedia needs a secure origin.
    private static let base = URL(string: "https://keyboard-mic.vowrite.invalid/")!

    init(host: UIView) { self.host = host }

    func open() {
        guard web == nil, let host else { onFailure?(); return }
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        // Keeps self alive until `close`, so a page can never outlive its owner.
        configuration.userContentController.add(self, name: Self.channel)
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: configuration)
        web.alpha = 0.01 // WebKit treats a hidden view as being in the background.
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        web.uiDelegate = self
        web.navigationDelegate = self
        host.insertSubview(web, at: 0)
        self.web = web
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.fail() }
        }
        web.loadHTMLString(Self.page, baseURL: Self.base)
    }

    func keepAlive() { web?.evaluateJavaScript("beat(); 0") }

    /// Waits for WebKit to confirm that capture ended. After one second it removes the page
    /// anyway, which ends capture too.
    func close(_ done: @escaping () -> Void) {
        onAudio = nil
        onFailure = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        guard let web else { return done() }
        self.web = nil
        var held: WKWebView? = web
        let release = {
            guard let view = held else { return }
            held = nil
            view.stopLoading()
            view.configuration.userContentController.removeScriptMessageHandler(forName: Self.channel)
            view.removeFromSuperview()
            done()
        }
        web.evaluateJavaScript("stopCapture(); 0")
        web.setMicrophoneCaptureState(.none) { release() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { release() }
    }

    private func fail() {
        guard web != nil else { return }
        onFailure?()
        if web != nil { close {} } // The owner is gone.
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard web != nil, let body = message.body as? [String: Any] else { return }
        if let text = body["pcm"] as? String, let rate = body["rate"] as? Double, let samples = Data(base64Encoded: text) {
            onAudio?(samples, rate)
        } else {
            fail()
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone && origin.host == Self.base.host ? .grant : .deny)
    }

    // Only the fixed string may load. The page's own policy blocks every other request.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(loaded ? .cancel : .allow)
        loaded = true
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { fail() }

    private static let page = """
    <!doctype html><html><head>
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'">
    </head><body><script>
    const post = m => window.webkit.messageHandlers.\(channel).postMessage(m);
    let stopped = false, stream, context, source, processor, watchdog, last = performance.now();
    function beat() { last = performance.now(); }
    function stopCapture() {
      stopped = true;
      clearInterval(watchdog);
      if (processor) { processor.onaudioprocess = null; processor.disconnect(); }
      if (source) source.disconnect();
      if (stream) stream.getTracks().forEach(t => t.stop());
      if (context && context.state !== 'closed') context.close().catch(() => {});
    }
    function fail() { if (!stopped) { stopCapture(); post({ fail: true }); } }
    function send(data, rate) {
      const pcm = new DataView(new ArrayBuffer(data.length * 2));
      for (let i = 0; i < data.length; i++) {
        const v = Math.max(-1, Math.min(1, data[i]));
        pcm.setInt16(i * 2, Math.round(v * 32767), true);
      }
      post({ pcm: btoa(String.fromCharCode.apply(null, new Uint8Array(pcm.buffer))), rate: rate });
    }
    addEventListener('pagehide', stopCapture);
    (async () => {
      // No beat for 3 seconds: the keyboard was suspended or closed.
      watchdog = setInterval(() => { if (performance.now() - last > 3000) fail(); }, 500);
      try {
        const session = navigator.audioSession;
        if (session) {
          session.type = 'play-and-record';
          session.onstatechange = () => { if (session.state === 'interrupted') fail(); };
        }
        const s = await navigator.mediaDevices.getUserMedia({ audio: true, video: false });
        if (stopped) { s.getTracks().forEach(t => t.stop()); return; }
        stream = s;
        s.getAudioTracks()[0].onended = fail;
        context = new AudioContext();
        await context.resume();
        if (stopped) return;
        processor = context.createScriptProcessor(2048, 1, 1);
        processor.onaudioprocess = e => send(e.inputBuffer.getChannelData(0), context.sampleRate);
        source = context.createMediaStreamSource(s);
        source.connect(processor);
        processor.connect(context.destination); // The output is never written, so it stays silent.
        context.onstatechange = () => { if (context.state !== 'running') fail(); };
      } catch (e) { fail(); }
    })();
    </script></body></html>
    """
}
