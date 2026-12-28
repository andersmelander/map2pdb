unit debug.info.reader.tds;

(*
 * Copyright (c) 2026 Anders Melander
 *
 * This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/.
 *)

interface

{$RTTI EXPLICIT METHODS([]) PROPERTIES([]) FIELDS([])}

uses
  debug.info.reader.td32;

// -----------------------------------------------------------------------------
//
//      TDebugInfoTdsReader
//
// -----------------------------------------------------------------------------
// Debug info reader for Borland / Embarcadero TDS (Turbo Debug Symbols) files.
// Borland TDS files contain TD32 debug records and sub-sections.
// -----------------------------------------------------------------------------
type
  TDebugInfoTdsReader = class(TDebugInfoTd32Reader)
  end;


// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------

implementation

end.
