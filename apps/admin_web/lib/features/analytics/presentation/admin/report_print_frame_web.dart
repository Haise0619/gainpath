import 'package:flutter/material.dart';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

Widget reportPrintFrame(String html) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      frame.title = 'GainPath report print preview';
      frame.setAttribute('sandbox', 'allow-scripts allow-modals');
      frame.style.width = '100%';
      frame.style.height = '100%';
      frame.style.border = '0';
      frame.srcdoc = html.toJS;
    });
