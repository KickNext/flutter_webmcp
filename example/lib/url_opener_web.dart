@JS()
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Opens [url] in a new browser tab.
void openExternalUrl(String url) {
  _window.callMethod<JSAny?>(
    'open'.toJS,
    url.toJS,
    '_blank'.toJS,
    'noopener,noreferrer'.toJS,
  );
}

@JS('window')
external JSObject get _window;
