// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import Foundation
import Testing

@testable import webview_flutter_wkwebview

#if os(iOS)
  import Flutter
  import UIKit
#endif

@Suite struct WebViewFlutterPluginTests {
  #if os(iOS)
    @MainActor @Test func instanceManagerIsDeallocatedInApplicationWillTerminate() async throws {
      let plugin = WebViewFlutterPlugin(binaryMessenger: TestBinaryMessenger())
      plugin.proxyApiRegistrar!.setUp()

      let view = UIView()
      _ = plugin.proxyApiRegistrar!.instanceManager.addHostCreatedInstance(view)

      // Attaches an associated object to the InstanceManager to listen for when it is deallocated.
      var finalizer: TestFinalizer? = TestFinalizer()

      let key = malloc(1)!
      defer {
        free(key)
      }
      objc_setAssociatedObject(
        plugin.proxyApiRegistrar!.instanceManager, key, finalizer, .OBJC_ASSOCIATION_RETAIN)

      await confirmation("Wait for InstanceManager to be deallocated.") { confirm in
        TestFinalizer.onDeinit = {
          confirm()
        }

        // Ensure method is from `FlutterApplicationLifeCycleDelegate`.
        (plugin as FlutterApplicationLifeCycleDelegate).applicationWillTerminate!(
          UIApplication.shared)
        #expect(plugin.proxyApiRegistrar == nil)

        finalizer = nil
      }
    }

    // Carrington TASK-1836 (Crashlytics 7c7410c9ffd5e681082f939d989e7bf0): a
    // scene disconnect leaves the process and its engine running, so a message
    // the engine dispatched, or a reply still pending, is decoded afterwards by
    // the codec the handlers captured. The codec holds the registrar `unowned`;
    // freeing the registrar at the disconnect aborted that decode ("Attempted
    // to read an unowned reference but object ... was already destroyed").
    // The registrar and its instances now live until the engine detaches, as
    // they did before the app adopted UIScene.
    @MainActor @Test func registrarAndInstancesSurviveSceneDidDisconnect() throws {
      let plugin = WebViewFlutterPlugin(binaryMessenger: TestBinaryMessenger())
      plugin.proxyApiRegistrar!.setUp()

      let view = UIView()
      let identifier = plugin.proxyApiRegistrar!.instanceManager.addHostCreatedInstance(view)

      let scene = UIApplication.shared.connectedScenes.first!

      // Ensure method is from `FlutterSceneLifeCycleDelegate`.
      (plugin as FlutterSceneLifeCycleDelegate).sceneDidDisconnect?(scene)

      #expect(plugin.proxyApiRegistrar != nil)
      let instance: UIView? = plugin.proxyApiRegistrar?.instanceManager.instance(
        forIdentifier: identifier)
      #expect(instance === view)
    }

    @MainActor @Test func codecDecodesAHeldReferenceAfterSceneDidDisconnect() throws {
      let plugin = WebViewFlutterPlugin(binaryMessenger: TestBinaryMessenger())
      plugin.proxyApiRegistrar!.setUp()

      let view = UIView()
      _ = plugin.proxyApiRegistrar!.instanceManager.addHostCreatedInstance(view)

      // Only the codec is held here, as a dispatched message's handler holds
      // it: the plugin keeps the only strong reference to the registrar.
      let codec = plugin.proxyApiRegistrar!.codec
      let message = codec.encode(view)

      let scene = UIApplication.shared.connectedScenes.first!
      (plugin as FlutterSceneLifeCycleDelegate).sceneDidDisconnect?(scene)

      // Before the fix this aborts in the codec's reader(with:).
      let decoded = codec.decode(message) as AnyObject?
      #expect(decoded === view)
    }
  #endif
}

class TestFinalizer {
  static var onDeinit: (() -> Void)?

  deinit {
    Self.onDeinit?()
  }
}
