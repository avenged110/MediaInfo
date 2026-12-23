// MARK: - main.swift
// Copyright © 2026 avenged110.
// SPDX-License-Identifier: GPL-3.0-only
//
// The reader: an XPC service inside the app. macOS starts one for each connection of the app, and it ends
// with that connection. It shows nothing and keeps nothing.

import Foundation

let service = ReaderService(), listener = NSXPCListener.service()
listener.delegate = service
listener.resume()  // runs the main run loop, and never returns
