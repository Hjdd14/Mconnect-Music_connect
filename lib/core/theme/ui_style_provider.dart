// Compatibility shim.
//
// The style model moved to `lib/core/design/design_style.dart` when the app
// gained a second complete visual language (flat / glass) on both platforms.
// This file stays so the ~50 existing imports keep working unchanged; new code
// should import the design file directly.
export '../design/design_style.dart';
