unit debug.info.reader.td32;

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
  System.Generics.Collections,
  System.Classes,
  System.SysUtils,
  debug.info,
  debug.info.reader;

type
  //
  // TD32 Header / Trailer Signature
  //
  // At the start of a TD32 block:
  //   Signature    = 'FB09', 'FB0A', 'FB0B', or 'FB00'
  //   HeaderOffset = Offset of first TTD32DirHeader from start of TTD32Header
  //
  // At the end of a TDS file or PE file with embedded TD32:
  //   Signature    = 'FB09', 'FB0A', 'FB0B', or 'FB00'
  //   HeaderOffset = Size of the TD32 block (distance backwards from EOF to TTD32Header)
  //
  TTD32Header = packed record
    Signature: array[0..3] of AnsiChar; // 'FB09', 'FB0A', 'FB0B', 'FB00'
    HeaderOffset: Cardinal;             // Offset of first TTD32DirHeader (header) or block size (trailer)
  end;
  PTD32Header = ^TTD32Header;

  //
  // TD32 Subsection Directory Header
  //
  TTD32DirHeader = packed record
    Size: Word;                 // Size of TTD32DirHeader (typically 16)
    EntrySize: Word;            // Size of each TTD32DirEntry (typically 12)
    Count: Cardinal;            // Number of TTD32DirEntry entries
    NextOffset: Cardinal;       // Offset, from start of TTD32Header, to next TTD32DirHeader (0 = none)
    Flags: Cardinal;
    // Array of TTD32DirEntry follows
  end;
  PTD32DirHeader = ^TTD32DirHeader;

  //
  // TD32 Subsection Directory Entry
  //
  TTD32DirEntry = packed record
    Subtype: Word;              // Subsection type (sst* values)
    ModuleIndex: Word;          // Module index (1-based; 0 or $FFFF = global)
    Offset: Cardinal;           // Offset of subsection from start of TTD32Header
    Size: Cardinal;             // Subsection size in bytes
  end;
  PTD32DirEntry = ^TTD32DirEntry;

const
  // TD32 Subsection Types
  sstModule      = $0120;
  sstTypes       = $0121;
  sstPublic      = $0122;
  sstPublicSym   = $0123;
  sstSymbols     = $0124;
  sstAlignSym    = $0125;
  sstSrcLnSeg    = $0126;
  sstSrcModule   = $0127;
  sstLibraries   = $0128;
  sstGlobalSym   = $0129;
  sstGlobalPub   = $012A;
  sstGlobalTypes = $012B;
  sstNames       = $0130;

  // TD32 Symbol Record Kinds
  S_COMPILE   = $0001;
  S_GPROCREF  = $0020;
  S_GDATAREF  = $0021;
  S_LDATA32   = $0201;
  S_GDATA32   = $0202;
  S_PUB32     = $0203;
  S_LPROC32   = $0204;
  S_GPROC32   = $0205;

  // TD32 Segment Flags (TTD32ModuleSegment.Flags)
  TD32_SEG_DATA = $0000;
  TD32_SEG_CODE = $0001;

type
  //
  // sstModule header and segment descriptor
  //
  TTD32ModuleHeader = packed record
    OverlayNum: Word;           // Overlay index.

    LibIndex: Word;             // Index into sstLibraries subsection if this
                                // module was linked from a library.

    SegCount: Word;             // Number of segments this module contributes to.

    DebuggingStyle: array[0..1] of AnsiChar; // e.g. 'VC'

    NameIndex: Cardinal;        // 1-based index into sstNames for module name.
    TimeStamp: Cardinal;        // Time stamp from the OBJ/DCU file.
    Reserved: array[0..2] of Cardinal; // Reserved (typically 0).
    // Followed by SegCount * TTD32ModuleSegment
  end;
  PTD32ModuleHeader = ^TTD32ModuleHeader;

  TTD32ModuleSegment = packed record
    Segment: Word;              // 1-based segment index.

    Flags: Word;                // Logical segment attributes:
                                //   $0000: Data segment
                                //   $0001: Code segment

    Offset: Cardinal;           // Offset of data/code in segment.

    Size: Cardinal;             // Size of data/code in segment.
  end;
  PTD32ModuleSegment = ^TTD32ModuleSegment;

type
  //
  // sstSrcModule structures
  //
  TTD32SrcModuleHeader = packed record
    FileCount: Word;            // Number of source files in this module
    SegCount: Word;             // Number of code segments in this module
    // Followed by:
    //   BaseSrcFile: array[0..FileCount-1] of Cardinal (offsets from sstSrcModule start)
    //   StartEnd:    array[0..SegCount-1] of TTD32StartEnd
    //   SegIndices:  array[0..SegCount-1] of Word
  end;
  PTD32SrcModuleHeader = ^TTD32SrcModuleHeader;

  TTD32SrcFileHeader = packed record
    SegCount: Word;             // Number of segment line tables for this source file
    NameIndex: Cardinal;        // 1-based index into sstNames for source file name
    // Followed by:
    //   BaseSrcLn: array[0..SegCount-1] of Cardinal (offsets from sstSrcModule start)
    //   StartEnd:  array[0..SegCount-1] of TTD32StartEnd
  end;
  PTD32SrcFileHeader = ^TTD32SrcFileHeader;

  TTD32LineTableHeader = packed record
    Segment: Word;              // 1-based segment index
    LineCount: Word;            // Number of offset/line pairs
    // Followed by:
    //   Offsets: array[0..LineCount-1] of Cardinal
    //   Lines:   array[0..LineCount-1] of Word
  end;
  PTD32LineTableHeader = ^TTD32LineTableHeader;

type
  //
  // sstGlobalSym / sstGlobalPub headers
  //
  TTD32GlobalSymHeader = packed record
    SymHash: Word;
    AddrHash: Word;
    CbSymbol: Cardinal;
    CbSymHash: Cardinal;
    CbAddrHash: Cardinal;
    cUDTs: Cardinal;
    cOthers: Cardinal;
    cTotal: Cardinal;
    cNamespaces: Cardinal;
  end;
  PTD32GlobalSymHeader = ^TTD32GlobalSymHeader;

  TTD32GlobalPubHeader = packed record
    SymHash: Word;
    AddrHash: Word;
    CbSymbol: Cardinal;
    CbSymHash: Cardinal;
    CbAddrHash: Cardinal;
  end;
  PTD32GlobalPubHeader = ^TTD32GlobalPubHeader;

  //
  // TD32 Symbol Records (payload immediately after Length: Word; Kind: Word)
  //
  TTD32SymCompile = packed record
    Machine: Byte;
    Language: Byte;
    Flags: Word;
  end;
  PTD32SymCompile = ^TTD32SymCompile;

  TTD32SymGProcRef = packed record
    Unknown1: Cardinal;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    Unknown2: Cardinal;
    Offset: Cardinal;
    Segment: Word;
    Unknown3: Cardinal;
  end;
  PTD32SymGProcRef = ^TTD32SymGProcRef;

  TTD32SymData32 = packed record
    Offset: Cardinal;
    Segment: Word;
    Flags: Word;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    BrowserOffset: Cardinal;
  end;
  PTD32SymData32 = ^TTD32SymData32;

  TTD32SymProc32 = packed record
    Parent: Cardinal;
    End_: Cardinal;
    Next: Cardinal;
    ProcSize: Cardinal;
    DebugStart: Cardinal;
    DebugEnd: Cardinal;
    Offset: Cardinal;
    Segment: Word;
    Flags: Word;
    TypeIndex: Cardinal;
    NameIndex: Cardinal;
    BrowserOffset: Cardinal;
  end;
  PTD32SymProc32 = ^TTD32SymProc32;

// -----------------------------------------------------------------------------
//
//      TDebugInfoTD32Reader
//
// -----------------------------------------------------------------------------
// Base debug info reader for TD32 (Borland Turbo Debugger 32-bit) format
// -----------------------------------------------------------------------------
type
  TDebugInfoTD32Reader = class(TDebugInfoReader)
  private
    FNames: TArray<string>;
    FOffsetBias: Cardinal;
  protected
    class function IsValidTD32Signature(const Sig: array of AnsiChar): Boolean; static;
    class function DecodeTD32Bytes(P: PByte; Len: Integer): string; static;
    class function DemangleBorlandName(const Name: string): string; static;
    class function DemangleItaniumName(const Name: string): string; static;
    class function DemangleTD32Symbol(Module: TDebugInfoModule; const Name: string): string; static;

    function GetName(NameIndex: Cardinal): string;
    function AdjustOffset(RawOffset: Cardinal): Cardinal;

    procedure LoadNames(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader); virtual;
    procedure LoadModules(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;
    procedure LoadSourceFilesAndLines(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;
    procedure LoadSymbols(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo); virtual;

    procedure ParseSymbolStream(SymPtr, SymEnd: PByte; DebugInfo: TDebugInfo; var SymCount: Integer); virtual;

    procedure LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo); virtual;
  public
    procedure LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo); override;
  end;


// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------

implementation

uses
  Winapi.Windows,
  System.Character,
  System.Math,
  debug.info.reader.map;


// -----------------------------------------------------------------------------
//
//      TD32 Symbol Demangling Helpers
//
// -----------------------------------------------------------------------------
function StripGenericArity(const Name: string): string;
begin
  // Strip Borland/Delphi generic arity suffix "__N" (e.g. "TList__1" -> "TList")
  var PosSep := Name.LastIndexOf('__');
  if (PosSep > 0) and (PosSep + 2 < Name.Length) then
  begin
    var AllDigits := True;
    for var i := PosSep + 3 to Name.Length do
      if (not Name[i].IsDigit) then
      begin
        AllDigits := False;
        break;
      end;

    if AllDigits then
      Exit(Copy(Name, 1, PosSep));
  end;
  Result := Name;
end;

class function TDebugInfoTD32Reader.DemangleBorlandName(const Name: string): string;
var
  Len: Integer;

  function ParseTemplate(var Idx: Integer): string; forward;

  function ParseBorlandType(var Idx: Integer): string;
  begin
    Result := '';
    if (Idx > Len) then
      exit;

    // Skip pointer/reference/const/volatile/unsigned/signed qualifiers
    while (Idx <= Len) and CharInSet(Name[Idx], ['p', 'r', 'x', 'w', 'u', 's', 'o', 'h']) do
    begin
      // 'u' or 's' followed by a primitive type char (e.g. 'uc', 'us', 'ui')
      var C := Name[Idx];
      if (C = 'u') or (C = 's') then
      begin
        if (Idx + 1 <= Len) and CharInSet(Name[Idx + 1], ['c', 's', 'i', 'l', 'j']) then
        begin
          var Prim := Name[Idx + 1];
          Inc(Idx, 2);
          case Prim of
            'c': if C = 'u' then Exit('Byte') else Exit('ShortInt');
            's': if C = 'u' then Exit('Word') else Exit('SmallInt');
            'i': if C = 'u' then Exit('Cardinal') else Exit('Integer');
            'l': if C = 'u' then Exit('Cardinal') else Exit('Integer');
            'j': if C = 'u' then Exit('UInt64') else Exit('Int64');
          end;
        end;
      end;
      Inc(Idx);
    end;

    if (Idx > Len) then
      exit;

    // Length-prefixed qualified type name (e.g. 14System@TObject or 27System@%AnsiStringT$us$i0$%)
    if Name[Idx].IsDigit then
    begin
      var NumLen := 0;
      while (Idx <= Len) and Name[Idx].IsDigit do
      begin
        NumLen := NumLen * 10 + (Ord(Name[Idx]) - Ord('0'));
        Inc(Idx);
      end;
      var EndIdx := Min(Idx + NumLen - 1, Len);
      var RawType := Copy(Name, Idx, EndIdx - Idx + 1);
      Idx := EndIdx + 1;
      // Recursively demangle the embedded Borland type name
      Exit(DemangleBorlandName('@' + RawType));
    end;

    // Nested template directly
    if (Name[Idx] = '%') then
      Exit(ParseTemplate(Idx));

    // Constant value template argument (e.g. $i0$)
    if (Name[Idx] = '$') then
    begin
      Inc(Idx);
      if (Idx <= Len) and CharInSet(Name[Idx], ['i', 'l', 'j', 'u', 'c', 'b']) then
        Inc(Idx);
      var ValStart := Idx;
      while (Idx <= Len) and (Name[Idx] <> '$') and (Name[Idx] <> '%') do
        Inc(Idx);
      Result := Copy(Name, ValStart, Idx - ValStart);
      if (Idx <= Len) and (Name[Idx] = '$') then
        Inc(Idx);
      exit;
    end;

    // Primitive types
    var PrimChar := Name[Idx];
    Inc(Idx);
    case PrimChar of
      'v': Result := 'Pointer';
      'o': Result := 'Boolean';
      'b': Result := 'WideChar';
      'c': Result := 'AnsiChar';
      'z': Result := 'Boolean';
      'i': Result := 'Integer';
      'l': Result := 'LongInt';
      'j': Result := 'Int64';
      'f': Result := 'Single';
      'd': Result := 'Double';
      'g': Result := 'Extended';
    else
      Result := PrimChar;
    end;
  end;

  function ParseTemplate(var Idx: Integer): string;
  begin
    // Name[Idx] = '%'
    Inc(Idx);
    var NameStart := Idx;
    while (Idx <= Len) and (Name[Idx] <> '$') and (Name[Idx] <> '%') do
      Inc(Idx);

    var TemplateName := StripGenericArity(Copy(Name, NameStart, Idx - NameStart));

    if (Idx > Len) or (Name[Idx] = '%') then
    begin
      if (Idx <= Len) then
        Inc(Idx);
      Exit(TemplateName);
    end;

    // Skip '$' separating template name from template arguments
    Inc(Idx);

    var Args := '';
    while (Idx <= Len) and (Name[Idx] <> '%') do
    begin
      var PrevIdx := Idx;
      var Arg := ParseBorlandType(Idx);
      if (Arg <> '') then
      begin
        if (Args <> '') then
          Args := Args + ',';
        Args := Args + Arg;
      end;
      if (Idx = PrevIdx) then
        Inc(Idx); // Safety guard against malformed input
    end;

    if (Idx <= Len) and (Name[Idx] = '%') then
      Inc(Idx);

    if (Args <> '') then
      Result := TemplateName + '<' + Args + '>'
    else
      Result := TemplateName;
  end;

begin
  Len := Length(Name);
  if (Len < 2) or (Name[1] <> '@') then
    Exit(Name);

  // Skip leading '@'
  var Idx := 2;
  var Parts := '';

  while (Idx <= Len) do
  begin
    // Function signature / calling convention suffix ($q...) terminates the name
    if (Name[Idx] = '$') then
    begin
      if (Idx + 1 <= Len) and (Name[Idx + 1] = 'q') then
        break;

      // Borland special member names ($bctr, $bdtr, etc.)
      var SpecialStart := Idx;
      Inc(Idx);
      while (Idx <= Len) and (Name[Idx] <> '$') and (Name[Idx] <> '@') do
        Inc(Idx);
      var Special := Copy(Name, SpecialStart, Idx - SpecialStart);

      var Mapped := '';
      if (Special = '$bctr') then
        Mapped := 'Create'
      else
      if (Special = '$bdtr') then
        Mapped := 'Destroy'
      else
        Mapped := Special;

      if (Mapped <> '') then
      begin
        if (Parts <> '') then
          Parts := Parts + '.';
        Parts := Parts + Mapped;
      end;

      // Skip any remaining $q... signature
      if (Idx <= Len) and (Name[Idx] = '$') then
        break;
      if (Idx <= Len) and (Name[Idx] = '@') then
        Inc(Idx);
      continue;
    end;

    // '@' separator between scopes
    if (Name[Idx] = '@') then
    begin
      Inc(Idx);
      // Double '@@' indicates a compiler-internal symbol starting with '@' (e.g. @InitExe)
      if (Idx <= Len) and (Name[Idx] = '@') then
        continue;
      continue;
    end;

    // Template segment %Name__N$args%
    if (Name[Idx] = '%') then
    begin
      var Tmpl := ParseTemplate(Idx);
      if (Tmpl <> '') then
      begin
        if (Parts <> '') then
          Parts := Parts + '.';
        Parts := Parts + Tmpl;
      end;
      continue;
    end;

    // Regular identifier segment up to '@', '$', or '%'
    var SegStart := Idx;
    while (Idx <= Len) and (Name[Idx] <> '@') and (Name[Idx] <> '$') and (Name[Idx] <> '%') do
      Inc(Idx);

    var Seg := Copy(Name, SegStart, Idx - SegStart);
    if (Seg <> '') then
    begin
      if (Parts <> '') then
        Parts := Parts + '.';
      Parts := Parts + Seg;
    end;
  end;

  if (Parts <> '') then
    Result := Parts
  else
    Result := Name;
end;

class function TDebugInfoTD32Reader.DemangleItaniumName(const Name: string): string;
var
  Len: Integer;
  Subs: TList<string>;

  function ReadLengthPrefixedIdent(var Idx: Integer): string;
  begin
    Result := '';
    var NumLen := 0;
    while (Idx <= Len) and Name[Idx].IsDigit do
    begin
      NumLen := NumLen * 10 + (Ord(Name[Idx]) - Ord('0'));
      Inc(Idx);
    end;
    if (NumLen > 0) and (Idx + NumLen - 1 <= Len) then
    begin
      Result := Copy(Name, Idx, NumLen);
      Inc(Idx, NumLen);
    end;
  end;

  function ParseSubstitution(var Idx: Integer): string;
  begin
    // Name[Idx] = 'S'
    Inc(Idx);
    Result := '';
    if (Idx > Len) then
      exit;

    if (Name[Idx] = '_') then
    begin
      Inc(Idx);
      if (Subs.Count > 0) then
        Result := Subs[0];
      exit;
    end;

    // Base-36 sequence ID followed by '_'
    var SeqId := 0;
    var HasDigits := False;
    while (Idx <= Len) and (Name[Idx] <> '_') do
    begin
      var C := Name[Idx];
      if (C >= '0') and (C <= '9') then
        SeqId := SeqId * 36 + (Ord(C) - Ord('0'))
      else
      if (C >= 'A') and (C <= 'Z') then
        SeqId := SeqId * 36 + (Ord(C) - Ord('A') + 10)
      else
        break;
      HasDigits := True;
      Inc(Idx);
    end;

    if (Idx <= Len) and (Name[Idx] = '_') then
      Inc(Idx);

    if HasDigits and (SeqId + 1 < Subs.Count) then
      Result := Subs[SeqId + 1];
  end;

  function ParseNestedName(var Idx: Integer; AddSub: Boolean): string; forward;
  function ParseTemplateArgs(var Idx: Integer): string; forward;

  function ParseItaniumType(var Idx: Integer): string;
  begin
    Result := '';
    if (Idx > Len) then
      exit;

    // Skip pointer / reference / const / volatile qualifiers
    while (Idx <= Len) and CharInSet(Name[Idx], ['P', 'R', 'K', 'V', 'O']) do
      Inc(Idx);

    if (Idx > Len) then
      exit;

    case Name[Idx] of
      'N':
        begin
          Inc(Idx);
          Result := ParseNestedName(Idx, True);
        end;

      'S':
        begin
          Result := ParseSubstitution(Idx);
          if (Idx <= Len) and (Name[Idx] = 'I') then
          begin
            Result := StripGenericArity(Result) + ParseTemplateArgs(Idx);
            Subs.Add(Result);
          end;
        end;

      'L':
        begin
          // Literal: L <type> <value> E
          Inc(Idx);
          if (Idx <= Len) then
            Inc(Idx); // Skip type char
          var ValStart := Idx;
          while (Idx <= Len) and (Name[Idx] <> 'E') do
            Inc(Idx);
          Result := Copy(Name, ValStart, Idx - ValStart);
          if (Idx <= Len) and (Name[Idx] = 'E') then
            Inc(Idx);
        end;

      'T':
        begin
          // Template parameter reference: T_ or T<n>_
          Inc(Idx);
          while (Idx <= Len) and (Name[Idx] <> '_') do
            Inc(Idx);
          if (Idx <= Len) then
            Inc(Idx);
          Result := 'T';
        end;

      '0'..'9':
        begin
          Result := ReadLengthPrefixedIdent(Idx);
          if (Idx <= Len) and (Name[Idx] = 'I') then
            Result := StripGenericArity(Result) + ParseTemplateArgs(Idx);
          if (Result <> '') then
            Subs.Add(Result);
        end;

      'v': begin Inc(Idx); Result := 'Pointer'; end;
      'b': begin Inc(Idx); Result := 'Boolean'; end;
      'a': begin Inc(Idx); Result := 'ShortInt'; end;
      'c': begin Inc(Idx); Result := 'AnsiChar'; end;
      'h': begin Inc(Idx); Result := 'Byte'; end;
      's': begin Inc(Idx); Result := 'SmallInt'; end;
      't': begin Inc(Idx); Result := 'Word'; end;
      'i': begin Inc(Idx); Result := 'Integer'; end;
      'j': begin Inc(Idx); Result := 'Cardinal'; end;
      'l': begin Inc(Idx); Result := 'LongInt'; end;
      'm': begin Inc(Idx); Result := 'LongWord'; end;
      'x': begin Inc(Idx); Result := 'Int64'; end;
      'y': begin Inc(Idx); Result := 'UInt64'; end;
      'f': begin Inc(Idx); Result := 'Single'; end;
      'd': begin Inc(Idx); Result := 'Double'; end;
      'e': begin Inc(Idx); Result := 'Extended'; end;
      'w': begin Inc(Idx); Result := 'Char'; end;
    else
      Inc(Idx);
    end;
  end;

  function ParseTemplateArgs(var Idx: Integer): string;
  begin
    // Name[Idx] = 'I'
    Inc(Idx);
    var Args := '';
    while (Idx <= Len) and (Name[Idx] <> 'E') do
    begin
      var PrevIdx := Idx;
      var Arg := ParseItaniumType(Idx);
      if (Arg <> '') then
      begin
        if (Args <> '') then
          Args := Args + ',';
        Args := Args + Arg;
      end;
      if (Idx = PrevIdx) then
        Inc(Idx);
    end;
    if (Idx <= Len) and (Name[Idx] = 'E') then
      Inc(Idx);
    Result := '<' + Args + '>';
  end;

  function ParseNestedName(var Idx: Integer; AddSub: Boolean): string;
  begin
    Result := '';

    // Skip optional CV-qualifiers on nested name
    while (Idx <= Len) and CharInSet(Name[Idx], ['r', 'V', 'K']) do
      Inc(Idx);

    while (Idx <= Len) and (Name[Idx] <> 'E') do
    begin
      var PrevIdx := Idx;
      var Part := '';

      if (Name[Idx] = 'S') then
      begin
        Part := ParseSubstitution(Idx);
        if (Part <> '') then
        begin
          if (Result <> '') then
            Result := Result + '.' + Part
          else
            Result := Part;
        end;
      end else
      if Name[Idx].IsDigit then
      begin
        Part := ReadLengthPrefixedIdent(Idx);
        var IsTemplate := (Idx <= Len) and (Name[Idx] = 'I');
        if IsTemplate then
          Part := StripGenericArity(Part);

        if (Part <> '') then
        begin
          if (Result <> '') then
            Result := Result + '.' + Part
          else
            Result := Part;

          // Record prefix substitution (except for the final unqualified name if not a template)
          if IsTemplate or ((Idx <= Len) and (Name[Idx] <> 'E')) then
            Subs.Add(Result);
        end;

        if IsTemplate then
        begin
          Result := Result + ParseTemplateArgs(Idx);
          if (Idx <= Len) and (Name[Idx] <> 'E') then
            Subs.Add(Result);
        end;
      end else
      if (Name[Idx] = 'C') and (Idx + 1 <= Len) and CharInSet(Name[Idx + 1], ['1', '2', '3']) then
      begin
        Inc(Idx, 2);
        if (Result <> '') then
          Result := Result + '.Create'
        else
          Result := 'Create';
      end else
      if (Name[Idx] = 'D') and (Idx + 1 <= Len) and CharInSet(Name[Idx + 1], ['0', '1', '2']) then
      begin
        Inc(Idx, 2);
        if (Result <> '') then
          Result := Result + '.Destroy'
        else
          Result := 'Destroy';
      end else
      if (Name[Idx] = 'I') then
      begin
        Result := StripGenericArity(Result) + ParseTemplateArgs(Idx);
        if (Idx <= Len) and (Name[Idx] <> 'E') then
          Subs.Add(Result);
      end else
        break;

      if (Idx = PrevIdx) then
        break;
    end;

    if (Idx <= Len) and (Name[Idx] = 'E') then
      Inc(Idx);

    if AddSub and (Result <> '') then
      Subs.Add(Result);
  end;

begin
  Len := Length(Name);
  if (Len < 5) or (not Name.StartsWith('_ZN')) then
    Exit(Name);

  Subs := TList<string>.Create;
  try
    var Idx := 4; // Past '_ZN'
    Result := ParseNestedName(Idx, False);
    if (Result = '') then
      Result := Name;
  finally
    Subs.Free;
  end;
end;

class function TDebugInfoTD32Reader.DemangleTD32Symbol(Module: TDebugInfoModule; const Name: string): string;
begin
  if (Name = '') then
    Exit('');

  if (Name[1] = '@') then
    Result := DemangleBorlandName(Name)
  else
  if Name.StartsWith('_ZN') then
    Result := DemangleItaniumName(Name)
  else
    Result := Name;

  // Strip module prefix case-insensitively (TD32 mangled unit names use
  // title-case, e.g. "System.Sysutils", while Module.Name is "System.SysUtils").
  if (Module <> nil) and (Module.Name <> '') and
     (Result.Length > Module.Name.Length) and
     (Result[Module.Name.Length + 1] = '.') and
     SameText(Copy(Result, 1, Module.Name.Length), Module.Name) then
    Delete(Result, 1, Module.Name.Length + 1);

  Result := DemangleMapSymbol(Module, Result);
end;


// -----------------------------------------------------------------------------
//
//      TDebugInfoTD32Reader
//
// -----------------------------------------------------------------------------
class function TDebugInfoTD32Reader.IsValidTD32Signature(const Sig: array of AnsiChar): Boolean;
begin
  Result := (Length(Sig) >= 4) and
    (Sig[0] = 'F') and (Sig[1] = 'B') and (Sig[2] = '0') and
    (Sig[3] in ['0', '9', 'A', 'B']);
end;

class function TDebugInfoTD32Reader.DecodeTD32Bytes(P: PByte; Len: Integer): string;
var
  Raw: RawByteString;
begin
  if (P = nil) or (Len <= 0) then
    Exit('');

  // Prefer UTF-8 decoding (Delphi 2009+ emits UTF-8 identifiers), falling back
  // to system ANSI code page if invalid UTF-8 sequences are encountered.
  SetString(Raw, PAnsiChar(P), Len);
  Result := UTF8ToUnicodeString(Raw);
  if (Length(Result) = 0) and (Len > 0) then
    Result := string(Raw);
end;

function TDebugInfoTD32Reader.GetName(NameIndex: Cardinal): string;
begin
  // TD32 name indices are 1-based into sstNames
  if (NameIndex > 0) and (NameIndex <= Cardinal(Length(FNames))) then
    Result := FNames[NameIndex - 1]
  else
    Result := '';
end;

function TDebugInfoTD32Reader.AdjustOffset(RawOffset: Cardinal): Cardinal;
begin
  if (FOffsetBias = 0) then
    Exit(RawOffset);

  // Delphi's 64-bit compiler (dcc64 -VT) emits standalone .tds offsets biased
  // by (-ImageBase) mod 2^32 (e.g. $FFC00000 for default ImageBase $00400000).
  // Subtract the bias using 32-bit modular arithmetic via UInt64 so range and
  // overflow checks (-$R+ -$Q+) are never triggered.
  Result := Cardinal((UInt64(RawOffset) + (UInt64($100000000) - UInt64(FOffsetBias))) and UInt64($FFFFFFFF));
end;

procedure TDebugInfoTD32Reader.LoadNames(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader);
begin
  Logger.Info('- Names');
  FNames := nil;

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstNames) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(Cardinal)) then
        continue;

      var Ptr := Memory + Entry.Offset;
      var EndPtr := Ptr + Entry.Size;

      var NameCount := PCardinal(Ptr)^;
      Inc(Ptr, SizeOf(Cardinal));

      SetLength(FNames, NameCount);
      var LoadedCount: Cardinal := 0;

      for var n := 0 to NameCount - 1 do
      begin
        if (Ptr >= EndPtr) then
          break;

        // Each name entry is stored as:
        //   LenByte: Byte (Length mod 256)
        //   Chars:   array of bytes (may contain embedded #0 in compiler-generated metadata)
        //   Term:    #0 byte
        var LenByte := Ptr^;
        Inc(Ptr);

        var StrStart := Ptr;
        var ActualLen: NativeUInt := LenByte;

        if (StrStart + ActualLen < EndPtr) and ((StrStart + ActualLen)^ = 0) then
        begin
          // Standard case (length <= 255): trust LenByte so embedded #0 bytes don't desync
          Ptr := StrStart + ActualLen + 1;
        end else
        begin
          // Long string (> 255 bytes, where LenByte = Length mod 256) or truncated:
          // advance past LenByte until the terminating #0.
          if (StrStart + ActualLen > EndPtr) then
            ActualLen := NativeUInt(EndPtr - StrStart);

          while (StrStart + ActualLen < EndPtr) and ((StrStart + ActualLen)^ <> 0) do
            Inc(ActualLen);

          if (StrStart + ActualLen < EndPtr) then
            Ptr := StrStart + ActualLen + 1
          else
            Ptr := EndPtr;
        end;

        FNames[n] := DecodeTD32Bytes(StrStart, Integer(ActualLen));
        Inc(LoadedCount);
      end;

      if (LoadedCount < NameCount) then
        SetLength(FNames, LoadedCount);

      Logger.Debug('  Loaded %d names from sstNames', [LoadedCount]);
      exit;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.LoadModules(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Modules');

  var CheckedBias := False;

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstModule) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(TTD32ModuleHeader)) then
        continue;

      var ModuleHeader := PTD32ModuleHeader(Memory + Entry.Offset);
      var SegCount := ModuleHeader.SegCount;

      if (SizeOf(TTD32ModuleHeader) + NativeUInt(SegCount) * SizeOf(TTD32ModuleSegment) > Entry.Size) then
      begin
        Logger.Warning('Module[%d] segment array exceeds subsection size', [Entry.ModuleIndex]);
        continue;
      end;

      var ModuleName := GetName(ModuleHeader.NameIndex);
      if (ModuleName = '') then
        ModuleName := Format('Module_%d', [Entry.ModuleIndex]);

      Logger.Debug('  Module[%d]: %s (SegCount: %d)', [Entry.ModuleIndex, ModuleName, SegCount]);

      var pSegment := PTD32ModuleSegment(PByte(ModuleHeader) + SizeOf(TTD32ModuleHeader));

      // Detect dcc64 -VT standalone .tds offset bias on the first module:
      // all non-zero segments start at the same 64KB-aligned high offset (>= $80000000,
      // equal to (-ImageBase) mod 2^32, e.g. $FFC00000 for ImageBase $00400000).
      if (not CheckedBias) and (SegCount > 0) then
      begin
        CheckedBias := True;
        var CandidateBias: Cardinal := 0;
        var HasCandidate := False;
        var UniformBias := True;
        var pCheck := pSegment;
        for var j := 0 to SegCount - 1 do
        begin
          if (pCheck.Segment > 0) then
          begin
            if (not HasCandidate) then
            begin
              CandidateBias := pCheck.Offset;
              HasCandidate := True;
            end else
            if (pCheck.Offset <> CandidateBias) then
            begin
              UniformBias := False;
              break;
            end;
          end;
          Inc(pCheck);
        end;

        if HasCandidate and UniformBias and (CandidateBias >= $80000000) and ((CandidateBias and $FFFF) = 0) then
        begin
          FOffsetBias := CandidateBias;
          Logger.Debug('  Detected biased 64-bit TDS offsets (bias: $%.8X)', [FOffsetBias]);
        end;
      end;

      for var j := 0 to SegCount - 1 do
      begin
        if (pSegment.Segment = 0) then
        begin
          Inc(pSegment);
          continue;
        end;

        var SegmentObj := DebugInfo.Segments.FindByIndex(pSegment.Segment);

        if (SegmentObj = nil) then
        begin
          var SegmentName: string;
          var SegmentClass: TDebugInfoSegmentClass;

          if ((pSegment.Flags and TD32_SEG_CODE) <> 0) then
          begin
            if (pSegment.Segment = 1) then
            begin
              SegmentName := '.text';
              SegmentClass := sctCODE;
            end else
            begin
              SegmentName := Format('.code%d', [pSegment.Segment]);
              SegmentClass := sctICODE;
            end;
          end else
          begin
            SegmentName := Format('SEG%d', [pSegment.Segment]);
            SegmentClass := sctDATA;
          end;

          // Keep Offset = 0 and Size = 0 while loading so CheckOverlap does not
          // trigger before all module sizes are known. Non-overlapping offsets
          // are assigned at the end of LoadDebugInfoFromMemory.
          SegmentObj := DebugInfo.Segments.Add(pSegment.Segment, SegmentName, SegmentClass);
          SegmentObj.Offset := 0;
          SegmentObj.Size := 0;
        end;

        if (pSegment.Size > 0) then
        begin
          var ModOffset := AdjustOffset(pSegment.Offset);
          var Existing := DebugInfo.Modules.FindOverlap(SegmentObj, ModOffset, pSegment.Size);
          if (Existing <> nil) then
            Logger.Warning('[%d] Modules overlap: %s and %s', [Entry.ModuleIndex, Existing.Name, ModuleName])
          else
            DebugInfo.Modules.Add(ModuleName, SegmentObj, ModOffset, pSegment.Size);
        end;

        Inc(pSegment);
      end;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.LoadSourceFilesAndLines(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Source files and Line numbers');

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (Entry.Subtype <> sstSrcModule) then
        continue;

      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) or (Entry.Size < SizeOf(TTD32SrcModuleHeader)) then
        continue;

      var BasePtr := Memory + Entry.Offset;
      var SrcHeader := PTD32SrcModuleHeader(BasePtr);
      var FileCount := SrcHeader.FileCount;

      if (SizeOf(TTD32SrcModuleHeader) + NativeUInt(FileCount) * SizeOf(Cardinal) > Entry.Size) then
        continue;

      var FileOffsetsPtr := PCardinal(BasePtr + SizeOf(TTD32SrcModuleHeader));

      for var f := 0 to FileCount - 1 do
      begin
        var FileOffset := PCardinal(PByte(FileOffsetsPtr) + NativeUInt(f) * SizeOf(Cardinal))^;
        if (NativeUInt(FileOffset) + SizeOf(TTD32SrcFileHeader) > Entry.Size) then
          continue;

        var FileHeaderPtr := BasePtr + FileOffset;
        var FileHeader := PTD32SrcFileHeader(FileHeaderPtr);
        var FileSegCount := FileHeader.SegCount;

        if (NativeUInt(FileOffset) + SizeOf(TTD32SrcFileHeader) + NativeUInt(FileSegCount) * SizeOf(Cardinal) > Entry.Size) then
          continue;

        var FileName := GetName(FileHeader.NameIndex);
        if (FileName = '') then
          continue;

        Logger.Debug('  Source file[%d]: %s', [f, FileName]);

        var SegOffsetsPtr := PCardinal(FileHeaderPtr + SizeOf(TTD32SrcFileHeader));

        for var s := 0 to FileSegCount - 1 do
        begin
          var SegOffset := PCardinal(PByte(SegOffsetsPtr) + NativeUInt(s) * SizeOf(Cardinal))^;
          if (NativeUInt(SegOffset) + SizeOf(TTD32LineTableHeader) > Entry.Size) then
            continue;

          var LineTablePtr := BasePtr + SegOffset;
          var LineTable := PTD32LineTableHeader(LineTablePtr);

          if (LineTable.Segment = 0) or (LineTable.LineCount = 0) then
            continue;

          // Verify both offset array (Cardinal) and line number array (Word) fit in subsection
          var LineTableBytes := SizeOf(TTD32LineTableHeader) +
            NativeUInt(LineTable.LineCount) * (SizeOf(Cardinal) + SizeOf(Word));
          if (NativeUInt(SegOffset) + LineTableBytes > Entry.Size) then
            continue;

          var SegmentObj := DebugInfo.Segments.FindByIndex(LineTable.Segment);
          if (SegmentObj = nil) then
            continue;

          var OffsetsPtr := PByte(LineTablePtr) + SizeOf(TTD32LineTableHeader);
          var LinesPtr := OffsetsPtr + NativeUInt(LineTable.LineCount) * SizeOf(Cardinal);

          for var l := 0 to LineTable.LineCount - 1 do
          begin
            var AbsOffset := AdjustOffset(PCardinal(OffsetsPtr + NativeUInt(l) * SizeOf(Cardinal))^);
            var LineNum := PWord(LinesPtr + NativeUInt(l) * SizeOf(Word))^;

            var Module := DebugInfo.Modules.FindByOffset(SegmentObj, AbsOffset);
            if (Module <> nil) then
            begin
              var SourceFile := Module.SourceFiles.Add(FileName);
              var RelOffset := AbsOffset - Module.Offset;
              Module.SourceLines.Add(SourceFile, LineNum, RelOffset);
            end;
          end;
        end;
      end;
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;
end;

procedure TDebugInfoTD32Reader.ParseSymbolStream(SymPtr, SymEnd: PByte; DebugInfo: TDebugInfo; var SymCount: Integer);
const
  CV_CFL_80386 = $03;
  CV_CFL_AMD64 = $D0;
begin
  while (SymPtr + 4 <= SymEnd) do
  begin
    var RecordLen := PWord(SymPtr)^;
    if (RecordLen < 2) or (SymPtr + RecordLen + 2 > SymEnd) then
      break;

    var RecordKind := PWord(SymPtr + 2)^;
    var DataPtr := SymPtr + 4;
    var DataLen := RecordLen - 2;

    var SymName := '';
    var SymSegment: Word := 0;
    var SymOffset: Cardinal := 0;
    var ValidSym := False;

    case RecordKind of
      S_COMPILE:
        begin
          if (DebugInfo.Architecture = IMAGE_FILE_MACHINE_UNKNOWN) and (DataLen >= SizeOf(TTD32SymCompile)) then
          begin
            var CompileRec := PTD32SymCompile(DataPtr);
            case CompileRec.Machine of
              CV_CFL_80386:
                DebugInfo.Architecture := IMAGE_FILE_MACHINE_I386;

              CV_CFL_AMD64:
                DebugInfo.Architecture := IMAGE_FILE_MACHINE_AMD64;
            end;
          end;
        end;

      S_GPROCREF:
        begin
          if (DataLen >= SizeOf(TTD32SymGProcRef)) then
          begin
            var ProcRef := PTD32SymGProcRef(DataPtr);
            SymOffset := ProcRef.Offset;
            SymSegment := ProcRef.Segment;
            SymName := GetName(ProcRef.NameIndex);
            ValidSym := True;
          end;
        end;

      S_LDATA32, S_GDATA32, S_PUB32:
        begin
          if (DataLen >= SizeOf(TTD32SymData32)) then
          begin
            var DataRec := PTD32SymData32(DataPtr);
            SymOffset := DataRec.Offset;
            SymSegment := DataRec.Segment;
            SymName := GetName(DataRec.NameIndex);
            ValidSym := True;
          end;
        end;

      S_LPROC32, S_GPROC32:
        begin
          if (DataLen >= SizeOf(TTD32SymProc32)) then
          begin
            var ProcRec := PTD32SymProc32(DataPtr);
            SymOffset := ProcRec.Offset;
            SymSegment := ProcRec.Segment;
            SymName := GetName(ProcRec.NameIndex);
            ValidSym := True;
          end;
        end;
    end;

    if ValidSym and (SymName <> '') and (SymSegment > 0) then
    begin
      SymOffset := AdjustOffset(SymOffset);
      var SegmentObj := DebugInfo.Segments.FindByIndex(SymSegment);
      if (SegmentObj <> nil) then
      begin
        var Module := DebugInfo.Modules.FindByOffset(SegmentObj, SymOffset);
        if (Module <> nil) then
        begin
          SymName := DemangleTD32Symbol(Module, SymName);
          if (SymName <> '') then
          begin
            var RelOffset := SymOffset - Module.Offset;
            if (Module.Symbols.Add(SymName, RelOffset) <> nil) then
              Inc(SymCount);
          end;
        end;
      end;
    end;

    Inc(SymPtr, RecordLen + 2);
  end;
end;

procedure TDebugInfoTD32Reader.LoadSymbols(Memory: PByte; MemorySize: NativeUInt; DirHeader: PTD32DirHeader; DebugInfo: TDebugInfo);
begin
  Logger.Info('- Symbols');

  var TotalSymCount := 0;

  while (DirHeader <> nil) do
  begin
    if (DirHeader.Size < SizeOf(TTD32DirHeader)) or (DirHeader.EntrySize < SizeOf(TTD32DirEntry)) then
      break;

    var DirEntries := PByte(DirHeader) + DirHeader.Size;

    for var i := 0 to DirHeader.Count - 1 do
    begin
      var EntryOffset := NativeUInt(DirEntries - Memory) + NativeUInt(i) * DirHeader.EntrySize;
      if (EntryOffset + SizeOf(TTD32DirEntry) > MemorySize) then
        break;

      var Entry := PTD32DirEntry(Memory + EntryOffset);
      if (NativeUInt(Entry.Offset) + Entry.Size > MemorySize) then
        continue;

      var SymPtr := Memory + Entry.Offset;
      var SymEnd := SymPtr + Entry.Size;
      var SymCount := 0;

      case Entry.Subtype of
        sstAlignSym:
          begin
            // sstAlignSym begins with a 4-byte signature/version before symbol records
            if (Entry.Size > SizeOf(Cardinal)) then
            begin
              Inc(SymPtr, SizeOf(Cardinal));
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstGlobalSym:
          begin
            if (Entry.Size >= SizeOf(TTD32GlobalSymHeader)) then
            begin
              var SymHeader := PTD32GlobalSymHeader(SymPtr);
              Inc(SymPtr, SizeOf(TTD32GlobalSymHeader));
              if (SymHeader.CbSymbol > 0) and (SymPtr + SymHeader.CbSymbol <= SymEnd) then
                SymEnd := SymPtr + SymHeader.CbSymbol;
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstGlobalPub:
          begin
            if (Entry.Size >= SizeOf(TTD32GlobalPubHeader)) then
            begin
              var PubHeader := PTD32GlobalPubHeader(SymPtr);
              Inc(SymPtr, SizeOf(TTD32GlobalPubHeader));
              if (PubHeader.CbSymbol > 0) and (SymPtr + PubHeader.CbSymbol <= SymEnd) then
                SymEnd := SymPtr + PubHeader.CbSymbol;
              ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
            end;
          end;

        sstSymbols, sstPublicSym, sstPublic:
          begin
            ParseSymbolStream(SymPtr, SymEnd, DebugInfo, SymCount);
          end;
      else
        continue;
      end;

      Inc(TotalSymCount, SymCount);
    end;

    if (DirHeader.NextOffset <> 0) and (NativeUInt(DirHeader.NextOffset) + SizeOf(TTD32DirHeader) <= MemorySize) then
      DirHeader := PTD32DirHeader(Memory + DirHeader.NextOffset)
    else
      DirHeader := nil;
  end;

  Logger.Debug('  Loaded %d symbols total', [TotalSymCount]);

  for var Module in DebugInfo.Modules do
    Module.Symbols.CalculateSizes;
end;

procedure TDebugInfoTD32Reader.LoadDebugInfoFromMemory(Memory: PByte; Size: Int64; DebugInfo: TDebugInfo);
begin
  if (Memory = nil) or (Size < SizeOf(TTD32Header) + SizeOf(TTD32DirHeader)) then
    raise EDebugInfo.Create('Invalid TD32/TDS image: buffer too small');

  var BasePtr: PByte := Memory;
  var BaseSize: NativeUInt := NativeUInt(Size);
  var DirHeader: PTD32DirHeader := nil;

  // 1. Check offset 0 for TD32 header signature ('FB09', 'FB0A', 'FB0B', 'FB00')
  var Header := PTD32Header(BasePtr);
  if IsValidTD32Signature(Header.Signature) then
  begin
    var HeaderOffset: NativeUInt := Header.HeaderOffset;
    if (HeaderOffset >= SizeOf(TTD32Header)) and (HeaderOffset + SizeOf(TTD32DirHeader) <= BaseSize) then
      DirHeader := PTD32DirHeader(BasePtr + HeaderOffset);
  end;

  // 2. If not at offset 0, check the 8-byte TD32 EOF trailer (used by embedded
  //    TD32 in PE files and also present at the end of standalone TDS files).
  if (DirHeader = nil) then
  begin
    var Trailer := PTD32Header(Memory + NativeUInt(Size) - SizeOf(TTD32Header));
    if IsValidTD32Signature(Trailer.Signature) then
    begin
      var BlockSize: NativeUInt := Trailer.HeaderOffset;
      if (BlockSize >= SizeOf(TTD32Header) + SizeOf(TTD32DirHeader)) and (BlockSize <= NativeUInt(Size)) then
      begin
        var CandidateBase := Memory + (NativeUInt(Size) - BlockSize);
        var CandidateHeader := PTD32Header(CandidateBase);
        if IsValidTD32Signature(CandidateHeader.Signature) then
        begin
          var HeaderOffset: NativeUInt := CandidateHeader.HeaderOffset;
          if (HeaderOffset >= SizeOf(TTD32Header)) and (HeaderOffset + SizeOf(TTD32DirHeader) <= BlockSize) then
          begin
            BasePtr := CandidateBase;
            BaseSize := BlockSize;
            DirHeader := PTD32DirHeader(BasePtr + HeaderOffset);
            Logger.Info('- Located TD32 block via EOF trailer (Offset: $%.8X, Size: $%.8X)',
              [NativeUInt(BasePtr - Memory), BaseSize]);
          end;
        end;
      end;
    end;
  end;

  if (DirHeader = nil) then
  begin
    Logger.Error('Invalid TDS/TD32 signature or header');
    raise EDebugInfo.Create('Invalid TDS/TD32 file format');
  end;

  Logger.Info('Reading TD32/TDS debug info (Directory Entries: %d)', [DirHeader.Count]);

  FOffsetBias := 0;
  try
    LoadNames(BasePtr, BaseSize, DirHeader);
    LoadModules(BasePtr, BaseSize, DirHeader, DebugInfo);
    LoadSourceFilesAndLines(BasePtr, BaseSize, DirHeader, DebugInfo);
    LoadSymbols(BasePtr, BaseSize, DirHeader, DebugInfo);
  finally
    FNames := nil;
    FOffsetBias := 0;
  end;

  // Recalculate module sizes
  for var Module in DebugInfo.Modules do
    Module.CalculateSize;

  // Assign non-overlapping segment offsets/sizes for synthesized segments
  // (segments pre-populated from PE headers already have non-zero offsets).
  var NextOffset: TDebugInfoOffset := 0;
  for var Segment in DebugInfo.Segments do
  begin
    if (Segment.Offset > 0) or (Segment.Size > 0) then
      NextOffset := Max(NextOffset, Segment.Offset + Segment.Size);
  end;

  for var Segment in DebugInfo.Segments do
  begin
    var MaxSegmentSize := Segment.Size;
    for var Module in DebugInfo.Modules do
      if (Module.Segment = Segment) then
        MaxSegmentSize := Max(MaxSegmentSize, Module.Offset + Module.Size);

    if (MaxSegmentSize = 0) then
      continue;

    if (Segment.Offset = 0) and (Segment.Size = 0) then
    begin
      if (NextOffset > 0) then
        NextOffset := (NextOffset + $0FFF) and (not TDebugInfoOffset($0FFF));
      Segment.Offset := NextOffset;
      Segment.Size := MaxSegmentSize;
      NextOffset := Segment.Offset + Segment.Size;
    end else
    if (MaxSegmentSize > Segment.Size) then
      Segment.Size := MaxSegmentSize;
  end;
end;

procedure TDebugInfoTD32Reader.LoadFromStream(Stream: TStream; DebugInfo: TDebugInfo);
begin
  var OwnedStream: TMemoryStream := nil;
  try
    var MemoryStream: TCustomMemoryStream;

    if (not (Stream is TCustomMemoryStream)) or (Stream.Position <> 0) then
    begin
      OwnedStream := TMemoryStream.Create;
      MemoryStream := OwnedStream;

      MemoryStream.CopyFrom(Stream, Stream.Size - Stream.Position);
      MemoryStream.Position := 0;
    end else
      MemoryStream := TCustomMemoryStream(Stream);

    LoadDebugInfoFromMemory(PByte(MemoryStream.Memory), MemoryStream.Size, DebugInfo);
  finally
    OwnedStream.Free;
  end;
end;

end.
