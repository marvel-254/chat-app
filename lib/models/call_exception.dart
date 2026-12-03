// Copyright 2024 The BRO Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

/// Exception thrown when a call operation fails with a user-facing reason.
class CallException implements Exception {
  const CallException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => 'CallException: $message${code != null ? ' (code: $code)' : ''}';
}