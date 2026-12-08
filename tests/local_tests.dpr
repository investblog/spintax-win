{**
 * local_tests -- assertions the golden corpus structurally cannot make.
 *
 * The corpus schema has no field for line terminators other than LF, for a nil RNG,
 * for #include resolution, permutation <config> or plural lenient fallbacks (spec sec.8).
 * Every real bug in the sibling ports lived on exactly those surfaces, and two of this
 * port's own did too. A fix on an ungated surface is a fix that will silently regress.
 *
 * Expectations here are MEASURED AGAINST THE REFERENCE, never written by reading this
 * port. Where a case came from an outside measurement, the comment says so.
 *
 * Exits 1 on the first failure; the pre-push gate and CI both run it.
 *}
program local_tests;

{$IFDEF FPC}{$MODE DELPHI}{$H+}{$ENDIF}
{$APPTYPE CONSOLE}

uses
  SysUtils, Classes, Generics.Collections,
  {$IFDEF FPC}
  Spintax;
  {$ELSE}
  Spintax in '..\src\Spintax.pas';
  {$ENDIF}

var
  Failures: Integer = 0;
  Checks: Integer = 0;

function Hex(const s: string): string;
var i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do Result := Result + IntToHex(Ord(s[i]), 2) + ' ';
  Result := TrimRight(Result);
end;

procedure Check(const name, got, want: string);
begin
  Inc(Checks);
  if got = want then Exit;
  Inc(Failures);
  Writeln('FAIL ', name);
  Writeln('     want <', Hex(want), '>');
  Writeln('     got  <', Hex(got), '>');
end;

{ U+FF5B / U+FF5D -- the fullwidth braces the engine emits when a block is too malformed
  to render but must not throw. Spelled per string width, like the engine's own literals. }
function FullwidthBrace(opening: Boolean): string;
begin
  {$IFDEF UNICODE}
  if opening then Result := #$FF5B else Result := #$FF5D;
  {$ELSE}
  if opening then Result := #$EF#$BD#$9B else Result := #$EF#$BD#$9D;
  {$ENDIF}
end;

function RenderFirst(const tmpl: string): string;
var ctx: TSpContext;
begin
  ctx := Default(TSpContext);
  ctx.Locale := 'en';
  ctx.PostProcess := False;
  ctx.Rng := TFirstRng.Create;
  try
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free;
  end;
end;

function Verdict(const tmpl: string): string;
var d: TSpDiagList; i: Integer;
begin
  Result := 'valid';
  d := SpValidate(tmpl, 'en', nil);
  try
    for i := 0 to d.Count - 1 do
      if d[i].Severity = 'error' then Exit('invalid');
  finally
    d.Free;
  end;
end;

{ The reference scans directives with /^...$/gmu, and JavaScript's multiline anchors
  break on LF, CR, U+2028 and U+2029. Measured against the reference: the template
  `#set %x% = A` + CR + `%x%` renders CR + 'A' and validates as valid. This port used to
  split on LF alone, rendering nothing and reporting invalid. }
procedure TestLineTerminators;
const
  U2028 = {$IFDEF UNICODE} #$2028 {$ELSE} #$E2#$80#$A8 {$ENDIF};
  U2029 = {$IFDEF UNICODE} #$2029 {$ELSE} #$E2#$80#$A9 {$ENDIF};
begin
  Check('terminator/LF render',    RenderFirst('#set %x% = A'#10'%x%'), #10'A');
  Check('terminator/CR render',    RenderFirst('#set %x% = A'#13'%x%'), #13'A');
  { A directive line does not leave its CR whole. The reference's `[ \t]*\r?$` is greedy, so
    it takes the CR whenever $ still holds AFTER it -- and under /m that is end of input or
    ANY line terminator. So the CR goes for (end), CR, LF, U+2028 and U+2029, and survives
    only in front of an ordinary character, as in `terminator/CR render` above. All six
    measured 2026-07-25; this line first expected the CRLF back on a measurement never
    taken, and then, once corrected, the rule was written as "CRLF only", which is one shape
    out of five. }
  Check('terminator/CRLF render',  RenderFirst('#set %x% = A'#13#10'%x%'), #10'A');
  Check('terminator/CR at end of input', RenderFirst('#set %x% = A'#13), '');
  Check('terminator/CR before CR',  RenderFirst('#set %x% = A'#13#13'%x%'), #13'A');
  Check('terminator/CR before U2028',
        RenderFirst('#set %x% = A'#13 + U2028 + '%x%'), U2028 + 'A');
  Check('terminator/CR before U2029',
        RenderFirst('#set %x% = A'#13 + U2029 + '%x%'), U2029 + 'A');
  Check('terminator/CRLF def render', RenderFirst('#def %x% = A'#13#10'%x%'), #10'A');
  Check('terminator/CRLF two directives',
        RenderFirst('#set %x% = A'#13#10'#set %y% = B'#13#10'%x%%y%'), #10#10'AB');
  { ...and a line that is NOT a directive keeps its CRLF, because nothing matched it. }
  Check('terminator/CRLF plain line',
        RenderFirst('plain'#13#10'%x%'), 'plain'#13#10'%x%');
  Check('terminator/U2028 render', RenderFirst('#set %x% = A' + U2028 + '%x%'), U2028 + 'A');
  Check('terminator/U2029 render', RenderFirst('#set %x% = A' + U2029 + '%x%'), U2029 + 'A');

  Check('terminator/LF validate',    Verdict('#set %x% = A'#10'%x%'), 'valid');
  Check('terminator/CR validate',    Verdict('#set %x% = A'#13'%x%'), 'valid');
  Check('terminator/CRLF validate',  Verdict('#set %x% = A'#13#10'%x%'), 'valid');
  Check('terminator/U2028 validate', Verdict('#set %x% = A' + U2028 + '%x%'), 'valid');
  Check('terminator/U2029 validate', Verdict('#set %x% = A' + U2029 + '%x%'), 'valid');

  { A terminator inside a value must still end the directive, not be swallowed by it. }
  Check('terminator/CR ends the directive value',
        RenderFirst('#set %x% = A'#13'tail%x%'), #13'tailA');

  { What the value's right-trim removes, and what it must NOT. The rule is
    `(.*?)[ \t]*\r?$` -- spaces and tabs only. This port used PHP's rtrim charlist, which
    also eats \0 and \x0B, so a value ending in either came out short. Measured against the
    reference 2026-07-25; 720 cases of it in the commit's differential.

    The probe is a TOP-LEVEL reference, where a value is finished text. It used to be
    `[%x%]`, and that stopped measuring the directive trim on 2026-09-12: a value written
    directly inside a construct is now spliced as text and the construct re-read (spec
    sec.5.9), and the permutation parser PHP-trims its elements -- so the bracket probe eats
    the NUL and the VT the directive kept, in every engine. Re-measured against
    @spintax/core 0.7.0 on both probes; the last check pins the bracket shape so the
    difference stays visible rather than being absorbed. }
  Check('trim/space tail',   RenderFirst('#set %x% = A  '#10'%x%'), #10'A');
  Check('trim/tab tail',     RenderFirst('#set %x% = A'#9#10'%x%'), #10'A');
  Check('trim/formfeed kept',RenderFirst('#set %x% = A'#12#10'%x%'), #10'A'#12);
  Check('trim/NUL kept',     RenderFirst('#set %x% = A'#0#10'%x%'), #10'A'#0);
  Check('trim/VT kept',      RenderFirst('#set %x% = A'#11#10'%x%'), #10'A'#11);
  Check('trim/VT kept in def',RenderFirst('#def %x% = A'#11#10'%x%'), #10'A'#11);
  Check('trim/VT-only value', RenderFirst('#set %x% = '#11#10'%x%'), #10#11);
  Check('trim/NUL inside',   RenderFirst('#set %x% = A'#0'B'#10'%x%'), #10'A'#0'B');
  Check('trim/NUL-in-a-bracket-is-element-trim',
        RenderFirst('#set %x% = A'#0#10'[%x%]'), #10'A');

  { Dropping the CR feeds the blank-run collapse -- three or more bare LFs become two --
    which a CRLF run used to be invisible to. Three CRLF directive lines now collapse the
    way three LF ones always did, and a mixed run collapses only the part that became bare
    LFs. Both measured. }
  Check('terminator/CRLF directives collapse',
        RenderFirst('#set %a% = 1'#13#10'#set %b% = 2'#13#10'#set %c% = 3'#13#10'X'),
        #10#10'X');
  Check('terminator/mixed directives collapse',
        RenderFirst('#set %a% = 1'#13#10'#set %b% = 2'#10'#set %c% = 3'#13'#set %d% = 4'#10'X'),
        #10#10#13#10'X');
end;

{ The reference's render() always builds an rng (Math.random when no seed is given), so
  a nil Rng here is the analogue of "no seed" and must render rather than crash. It used
  to raise EAccessViolation from inside the walk. Only the shape is asserted -- the value
  is deliberately random. }
procedure TestNilRng;
var ctx: TSpContext; got: string;
begin
  Inc(Checks);
  ctx := Default(TSpContext);
  ctx.Locale := 'en';
  ctx.PostProcess := False;
  ctx.Rng := nil;
  try
    got := SpRender('{a|b}', ctx);
    if (got <> 'a') and (got <> 'b') then
    begin
      Inc(Failures);
      Writeln('FAIL nil-rng/renders one of the options, got <', got, '>');
    end;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('FAIL nil-rng/must not raise, got ', E.ClassName, ': ', E.Message);
    end;
  end;
end;

{ TMulberry32Rng is 32-bit wraparound arithmetic, and NOTHING else exercises it: the
  corpus skips every kind:rng case by design, so the generator ran untested until a nil
  Ctx.Rng started defaulting to it. Under Delphi's Debug configuration, which enables
  overflow checks, every mix step raised EIntOverflow.

  Cross-engine RNG parity is a non-goal, so this asserts only what must hold anywhere:
  it must not raise, it must stay inside the requested bounds, and the same seed must
  reproduce within this engine. }
procedure TestSeededRng;
var r1, r2: TSpRng; i, v, a, b: Integer; seq1, seq2: string;
begin
  Inc(Checks);
  try
    r1 := TMulberry32Rng.Create(12345);
    r2 := TMulberry32Rng.Create(12345);
    try
      seq1 := ''; seq2 := ''; a := 0; b := 9;
      for i := 1 to 200 do
      begin
        v := r1.Next(a, b);
        if (v < a) or (v > b) then
        begin
          Inc(Failures);
          Writeln('FAIL seeded-rng/out of bounds: ', v);
          Exit;
        end;
        seq1 := seq1 + IntToStr(v);
        seq2 := seq2 + IntToStr(r2.Next(a, b));
      end;
      if seq1 <> seq2 then
      begin
        Inc(Failures);
        Writeln('FAIL seeded-rng/same seed must reproduce within this engine');
      end;
    finally
      r1.Free; r2.Free;
    end;
  except
    on E: Exception do
    begin
      Inc(Failures);
      Writeln('FAIL seeded-rng/must not raise, got ', E.ClassName, ': ', E.Message);
    end;
  end;
end;

{ Raw code UNITS of a string, decoded by NOTHING of ours. A reviewer showed the previous
  assertions could not detect a broken encoder: CpList decoded with SpCodePointAt, whose
  only caller was SpCodePointToStr, so any mutually-consistent pair of bugs passed --
  demonstrated by making the encoder emit overlong sequences, with all 163 checks still
  green. These pin the bytes/units against values measured from Node. }
function RawUnits(const s: string): string;
var i: Integer;
begin
  Result := '';
  for i := 1 to Length(s) do
  begin
    if i > 1 then Result := Result + ' ';
    {$IFDEF UNICODE}
    Result := Result + '$' + IntToHex(Ord(s[i]), 4);
    {$ELSE}
    Result := Result + '$' + IntToHex(Ord(s[i]), 2);
    {$ENDIF}
  end;
end;

{ Encodings measured from Node, per string width. Independent of our decoder. }
procedure TestEncoding;
  procedure E(cp: LongWord; const utf8, utf16: string);
  begin
    {$IFDEF UNICODE}
    Check('encode ' + IntToHex(cp, 4), RawUnits(SpCodePointToStr(cp)), utf16);
    {$ELSE}
    Check('encode ' + IntToHex(cp, 4), RawUnits(SpCodePointToStr(cp)), utf8);
    {$ENDIF}
  end;
begin
  E($0041, '$41', '$0041');
  E($007F, '$7F', '$007F');
  E($0080, '$C2 $80', '$0080');
  E($00E9, '$C3 $A9', '$00E9');
  E($07FF, '$DF $BF', '$07FF');
  E($0800, '$E0 $A0 $80', '$0800');
  E($0430, '$D0 $B0', '$0430');
  E($FFFF, '$EF $BF $BF', '$FFFF');
  E($10000, '$F0 $90 $80 $80', '$D800 $DC00');
  E($1F600, '$F0 $9F $98 $80', '$D83D $DE00');
  E($10FFFF, '$F4 $8F $BF $BF', '$DBFF $DFFF');
  { Above the Unicode maximum there is no encoding; the UTF-16 arithmetic would otherwise
    emit two LOW surrogates. }
  Check('encode above-max is empty', RawUnits(SpCodePointToStr($110000)), '');
end;

{ The decoder's stated contract, which had no assertions at all. A regression returning
  cpLen = 0 would hang every scan built on it, silently. }
procedure TestDecoderContract;
  procedure D(const s: string; atIndex: Integer; wantCp: LongWord; wantLen: Integer;
              const name: string);
  var cp: LongWord; cpLen: Integer;
  begin
    cp := SpCodePointAt(s, atIndex, cpLen);
    Check('decode/' + name + ' cp', '$' + IntToHex(cp, 4), '$' + IntToHex(wantCp, 4));
    Check('decode/' + name + ' len', IntToStr(cpLen), IntToStr(wantLen));
  end;
begin
  D('', 1, 0, 1, 'empty string');
  D('A', 0, 0, 1, 'index below start');
  D('A', 5, 0, 1, 'index past end');
  {$IFNDEF UNICODE}
  { Malformed UTF-8 must yield the raw byte and advance by one, never stall. }
  D(#$C3, 1, $C3, 1, 'truncated 2-byte tail');
  D(#$E2#$82, 1, $E2, 1, 'truncated 3-byte tail');
  D(#$80'x', 1, $80, 1, 'stray continuation byte');
  D(#$FE'x', 1, $FE, 1, 'invalid lead byte');
  D(#$C3'x', 1, $C3, 1, 'lead byte with a non-continuation follower');
  { OVERLONG forms must be rejected, not decoded. C0 80 would otherwise manufacture
    U+0000 -- and NUL is the reference's placeholder delimiter, so two arbitrary bytes
    could fool a shielding scan. }
  D(#$C0#$80, 1, $C0, 1, 'overlong NUL');
  D(#$E0#$80#$80, 1, $E0, 1, 'overlong 3-byte');
  { F5.. decodes past U+10FFFF, which UTF-16 cannot represent. }
  D(#$F5#$8F#$BF#$BF, 1, $F5, 1, 'above Unicode maximum');
  { Valid sequences still decode. }
  D(#$C3#$A9, 1, $00E9, 2, 'valid 2-byte');
  D(#$F0#$9F#$98#$80, 1, $1F600, 4, 'valid 4-byte astral');
  {$ENDIF}
end;

{ Code points rendered as a space-separated hex list, so a failure shows WHICH code point
  differs instead of a glyph a terminal cannot draw. }
function CpList(const s: string): string;
var i, cpLen: Integer; cp: LongWord;
begin
  Result := '';
  i := 1;
  while i <= Length(s) do
  begin
    cp := SpCodePointAt(s, i, cpLen);
    if Result <> '' then Result := Result + ' ';
    Result := Result + '$' + IntToHex(cp, 4);
    Inc(i, cpLen);
  end;
end;

{ One code point against the reference's answers. Uppercase is asserted ONLY where the
  code point is Ll: the reference applies toUpperCase() to a Unicode-Ll capture and nowhere
  else, so the baked table is Ll-scoped on purpose. U+2170 is the case that makes this
  explicit -- it uppercases to U+2160 in JS but is Unicode N, and the engine never asks. }
procedure CheckCp(cp: LongWord; wantLl, wantL, wantN: Boolean; const wantUpper: string);
var got: string;
begin
  Check('unicode/Ll ' + IntToHex(cp, 4), BoolToStr(SpIsUniLower(cp), True), BoolToStr(wantLl, True));
  Check('unicode/L  ' + IntToHex(cp, 4), BoolToStr(SpIsUniLetter(cp), True), BoolToStr(wantL, True));
  Check('unicode/N  ' + IntToHex(cp, 4), BoolToStr(SpIsUniNumber(cp), True), BoolToStr(wantN, True));
  if wantUpper <> '' then
  begin
    got := CpList(SpUpperCodePoint(cp));
    Check('unicode/upper ' + IntToHex(cp, 4), got, wantUpper);
  end;
  { Round-trip: encoding a code point then decoding it must return the same value on both
    string widths. This is what catches a broken surrogate pair or UTF-8 sequence. }
  Check('unicode/roundtrip ' + IntToHex(cp, 4), CpList(SpCodePointToStr(cp)), '$' + IntToHex(cp, 4));
end;

{ The Unicode foundation the post-process stage is built on. Expectations generated from
  Node -- the same engine and Unicode version the reference runs on and the tables were
  baked from. Astral code points are included because they are two code units under UTF-16
  and four bytes under UTF-8, which is exactly where a naive scan breaks. }
procedure TestUnicodeTables;
begin
  Check('unicode/table version', SpUnicodeTableVersion, '17.0');
  CheckCp($0041, False, True , False, '');
  CheckCp($0061, True , True , False, '$0041');
  CheckCp($007A, True , True , False, '$005A');
  CheckCp($0030, False, False, True , '');
  CheckCp($00DF, True , True , False, '$0053 $0053');
  CheckCp($00E9, True , True , False, '$00C9');
  CheckCp($00FF, True , True , False, '$0178');
  CheckCp($0131, True , True , False, '$0049');
  CheckCp($0130, False, True , False, '');
  CheckCp($03B1, True , True , False, '$0391');
  CheckCp($03C2, True , True , False, '$03A3');
  CheckCp($0430, True , True , False, '$0410');
  CheckCp($044F, True , True , False, '$042F');
  CheckCp($0451, True , True , False, '$0401');
  CheckCp($1E9E, False, True , False, '');
  CheckCp($FB00, True , True , False, '$0046 $0046');
  CheckCp($FB03, True , True , False, '$0046 $0046 $0049');
  CheckCp($2028, False, False, False, '');
  CheckCp($1D41A, True , True , False, '$1D41A');
  CheckCp($10428, True , True , False, '$10400');
  CheckCp($1F600, False, False, False, '');
  CheckCp($0660, False, False, True , '');
  CheckCp($2160, False, False, True , '');
  CheckCp($2170, False, False, True , '');
end;

{ The reference uses TWO flag sets, and a reviewer caught the port assuming one.
  CAP_AFTER_BLOCK_RE is /giu/, where a property escape is CASE-FOLDED: Ll then also matches
  titlecase letters and the Greek iota-subscript forms. Steps 8, 9 and 11 are /u/ or /gu/
  and stay strict. Measured: 1446 extra code points under folding, 32 with a differing
  uppercase; L gains exactly one, U+0345; N gains none.

  Using the strict predicate for the block-tag step would leave those 32 uncapitalised
  after a block tag, where the reference capitalises them. Expectations from Node. }
procedure CheckFold(cp: LongWord; wantLlStrict, wantLlFold, wantLStrict, wantLFold: Boolean;
                    const wantUpper: string);
begin
  Check('fold/Ll-strict ' + IntToHex(cp, 4),
        BoolToStr(SpIsUniLower(cp), True), BoolToStr(wantLlStrict, True));
  Check('fold/Ll-folded ' + IntToHex(cp, 4),
        BoolToStr(SpIsUniLowerFolded(cp), True), BoolToStr(wantLlFold, True));
  Check('fold/L-strict ' + IntToHex(cp, 4),
        BoolToStr(SpIsUniLetter(cp), True), BoolToStr(wantLStrict, True));
  Check('fold/L-folded ' + IntToHex(cp, 4),
        BoolToStr(SpIsUniLetterFolded(cp), True), BoolToStr(wantLFold, True));
  { The uppercase table is built over the FOLDED set precisely so it serves both. }
  if wantUpper <> '' then
    Check('fold/upper ' + IntToHex(cp, 4), CpList(SpUpperCodePoint(cp)), wantUpper);
end;

procedure TestCaseFolding;
begin
  CheckFold($01C5, False, True , True , True , '$01C4');
  CheckFold($01C8, False, True , True , True , '$01C7');
  CheckFold($01CB, False, True , True , True , '$01CA');
  CheckFold($01F2, False, True , True , True , '$01F1');
  CheckFold($0345, False, True , False, True , '$0399');
  CheckFold($1F88, False, True , True , True , '$1F08 $0399');
  CheckFold($1F98, False, True , True , True , '$1F28 $0399');
  CheckFold($1FBC, False, True , True , True , '$0391 $0399');
  CheckFold($1FCC, False, True , True , True , '$0397 $0399');
  CheckFold($1FFC, False, True , True , True , '$03A9 $0399');
  CheckFold($0061, True , True , True , True , '$0041');
  CheckFold($0041, False, True , True , True , '$0041');
  CheckFold($0430, True , True , True , True , '$0410');
  CheckFold($0030, False, False, False, False, '$0030');
end;


{ A string from code points, so this file stays pure ASCII while still asserting on
  Cyrillic, Greek and Spanish text. Delphi reads an unmarked source as ANSI, so a literal
  here would be at the mercy of the machine's codepage. }
function U(const cps: array of LongWord): string;
var i: Integer;
begin
  Result := '';
  for i := Low(cps) to High(cps) do Result := Result + SpCodePointToStr(cps[i]);
end;

function RenderPP(const tmpl: string): string;
var ctx: TSpContext;
begin
  ctx := Default(TSpContext);
  ctx.Locale := 'en';
  ctx.PostProcess := True;
  ctx.Rng := TFirstRng.Create;
  try
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free;
  end;
end;

{ Post-process cases from a differential review against the reference. Each one was a
  DEFECT before it was a test: a stray UTF-8 continuation byte read as a Spanish opener
  (which ate the space after most Russian letters), a word boundary modelled as "previous
  char is not a word char" instead of a transition, ASCII-only folding for a mostly
  Cyrillic abbreviation list, bare schemes accepted as URLs, block-tag names compared for
  equality where the reference only needs a prefix, a lone tab rewritten to a space,
  Pascal Trim standing in for JS trim, an empty tag treated as a tag, and a greedy TLD
  that never backtracked to satisfy the trailing boundary.

  Expectations measured from the reference on 2026-07-22, and ALL re-measured on 2026-09-16
  against @spintax/core main when the stage moved to PCRE2's UCP classes: five had pinned the
  ASCII reading and were rewritten from the reference's output -- a Cyrillic label or TLD is a
  domain now, an underscore is a word character, NBSP is lead whitespace -- and renamed where
  the old name stated the old answer. }
procedure TestPostProcess;
begin
  Check('pp/cyrillic-space-kept', RenderPP(U([$0441, $0443, $043F, $0020, $0433, $043E, $0440, $044F, $0447, $0438, $0439])), U([$0421, $0443, $043F, $0020, $0433, $043E, $0440, $044F, $0447, $0438, $0439]));
  Check('pp/cyrillic-comma', RenderPP(U([$0421, $0020, $0443, $0432, $0430, $0436, $0435, $043D, $0438, $0435, $043C, $002C, $0020, $0418, $0432, $0430, $043D])), U([$0421, $0020, $0443, $0432, $0430, $0436, $0435, $043D, $0438, $0435, $043C, $002C, $0020, $0418, $0432, $0430, $043D]));
  Check('pp/greek-first-letter', RenderPP(U([$03BF, $0020, $03BA, $03CC, $03C3, $03BC, $03BF, $03C2])), U([$039F, $0020, $03BA, $03CC, $03C3, $03BC, $03BF, $03C2]));
  Check('pp/cyrillic-label-is-a-domain', RenderPP(U([$0076, $0069, $0073, $0069, $0074, $0020, $043F, $0440, $0438, $043C, $0435, $0440, $002E, $0063, $006F, $006D, $0020, $0074, $006F, $0064, $0061, $0079])), U([$0056, $0069, $0073, $0069, $0074, $0020, $043F, $0440, $0438, $043C, $0435, $0440, $002E, $0063, $006F, $006D, $0020, $0074, $006F, $0064, $0061, $0079]));
  Check('pp/cyrillic-tld-is-a-domain', RenderPP(U([$0076, $0069, $0073, $0069, $0074, $0020, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0440, $0444, $0020, $0074, $006F, $0064, $0061, $0079])), U([$0056, $0069, $0073, $0069, $0074, $0020, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0440, $0444, $0020, $0074, $006F, $0064, $0061, $0079]));
  Check('pp/abbrev-after-underscore-not-shielded', RenderPP(U([$005F, $0442, $002E, $0434, $002E, $0020, $006D, $006F, $0072, $0065])), U([$005F, $0442, $002E, $0020, $0414, $002E, $0020, $004D, $006F, $0072, $0065]));
  Check('pp/uppercase-cyrillic-abbrev', RenderPP(U([$0421, $041C, $002E, $0020, $0440, $0438, $0441, $0443, $043D, $043E, $043A])), U([$0421, $041C, $002E, $0020, $0440, $0438, $0441, $0443, $043D, $043E, $043A]));
  Check('pp/single-letter-cyrillic-abbrev', RenderPP(U([$0413, $002E, $0020, $041C, $043E, $0441, $043A, $0432, $0430])), U([$0413, $002E, $0020, $041C, $043E, $0441, $043A, $0432, $0430]));
  { A bare `//` scheme IS a URL since @spintax/core 0.13.0 (it pinned `https: //` before);
    mailto: and tel: still need a body -- the two checks below. }
  Check('pp/bare-scheme-is-a-url', RenderPP(U([$0073, $0065, $0065, $0020, $0068, $0074, $0074, $0070, $0073, $003A, $002F, $002F, $0020, $0068, $0065, $0072, $0065])), U([$0053, $0065, $0065, $0020, $0068, $0074, $0074, $0070, $0073, $003A, $002F, $002F, $0020, $0068, $0065, $0072, $0065]));
  Check('pp/bare-mailto-not-a-uri', RenderPP(U([$006D, $0061, $0069, $006C, $0074, $006F, $003A, $0020, $0073, $006F, $006D, $0065, $006F, $006E, $0065])), U([$004D, $0061, $0069, $006C, $0074, $006F, $003A, $0020, $0073, $006F, $006D, $0065, $006F, $006E, $0065]));
  Check('pp/bare-tel-not-a-uri', RenderPP(U([$0074, $0065, $006C, $003A, $0020, $0031, $0032, $0033, $0034, $0035])), U([$0054, $0065, $006C, $003A, $0020, $0031, $0032, $0033, $0034, $0035]));
  Check('pp/block-tag-prefix-pre', RenderPP(U([$0077, $006F, $0072, $0064, $0020, $003C, $0070, $0072, $0065, $003E, $0068, $0065, $006C, $006C, $006F])), U([$0057, $006F, $0072, $0064, $0020, $003C, $0070, $0072, $0065, $003E, $0048, $0065, $006C, $006C, $006F]));
  Check('pp/block-tag-prefix-thead', RenderPP(U([$0077, $006F, $0072, $0064, $0020, $003C, $0074, $0068, $0065, $0061, $0064, $003E, $0078])), U([$0057, $006F, $0072, $0064, $0020, $003C, $0074, $0068, $0065, $0061, $0064, $003E, $0058]));
  Check('pp/lone-tab-kept', RenderPP(U([$0061, $0009, $0062])), U([$0041, $0009, $0062]));
  Check('pp/tab-after-newline', RenderPP(U([$0061, $000A, $0009, $0062])), U([$0041, $000A, $0009, $0042]));
  Check('pp/empty-tag-is-literal', RenderPP(U([$0061, $002E, $0020, $003C, $003E, $0062])), U([$0041, $002E, $0020, $003C, $003E, $0062]));
  Check('pp/nbsp-is-lead-and-trimmed', RenderPP(U([$00A0, $0068, $0065, $006C, $006C, $006F, $00A0])), U([$0048, $0065, $006C, $006C, $006F]));
  Check('pp/email-then-cyrillic', RenderPP(U([$006D, $0065, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $043F])), U([$006D, $0065, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $043F]));
  Check('pp/domain-then-cyrillic-letter-no-boundary', RenderPP(U([$0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0421])), U([$0045, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0020, $0043, $006F, $006D, $0421]));
  Check('pp/url-keeps-sentence-stop', RenderPP(U([$0053, $0065, $0065, $0020, $0068, $0074, $0074, $0070, $0073, $003A, $002F, $002F, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $002E])), U([$0053, $0065, $0065, $0020, $0068, $0074, $0074, $0070, $0073, $003A, $002F, $002F, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $002E]));
  Check('pp/sentence-run-at-end', RenderPP(U([$0057, $006F, $0077, $0021, $0021, $0021])), U([$0057, $006F, $0077, $0021, $0021, $0021]));

  { The UCP classes (2026-09-16, @spintax/core 0.8.0 and #79), on shapes the corpus does not
    carry, each measured against the reference and each chosen so the old reading renders
    differently. The first two are a BYTE-string hazard only: a stray UTF-8 continuation byte
    decodes to itself, and $85 and $A0 are NEL and NBSP, so a pass stepping one byte at a time
    sees whitespace inside U+0405 and U+0420 and deletes half of the letter before punctuation.
    The punycode pair counts CODE POINTS -- thirty U+017F are sixty bytes, past the 59 a byte
    count would allow -- and the email pair makes the two letters PCRE2's caseless class folds
    in decide whether the address is shielded at all. }
  Check('pp/dze-before-comma-is-no-space', RenderPP(U([$0078, $0405, $002C, $0020, $0079])), U([$0058, $0405, $002C, $0020, $0079]));
  Check('pp/er-before-stop-is-no-space', RenderPP(U([$0078, $0420, $002E, $0020, $0079])), U([$0058, $0420, $002E, $0020, $0059]));
  Check('pp/mongolian-vs-is-whitespace', RenderPP(U([$0065, $006E, $0064, $002E, $180E, $006E, $0065, $0078, $0074])), U([$0045, $006E, $0064, $002E, $180E, $004E, $0065, $0078, $0074]));
  Check('pp/arabic-indic-digit-after-stop', RenderPP(U([$0061, $002E, $0661, $0062])), U([$0041, $002E, $0661, $0062]));
  Check('pp/kelvin-sign-in-block-tag-name', RenderPP(U([$003C, $0062, $006C, $006F, $0063, $212A, $0071, $0075, $006F, $0074, $0065, $003E, $0078])), U([$003C, $0062, $006C, $006F, $0063, $212A, $0071, $0075, $006F, $0074, $0065, $003E, $0058]));
  Check('pp/email-local-kelvin', RenderPP(U([$006D, $0061, $0069, $006C, $0020, $0061, $0062, $002E, $212A, $0061, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0020, $006E, $006F, $0077])), U([$004D, $0061, $0069, $006C, $0020, $0061, $0062, $002E, $212A, $0061, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0020, $006E, $006F, $0077]));
  Check('pp/email-local-long-s', RenderPP(U([$006D, $0061, $0069, $006C, $0020, $0061, $0062, $002E, $017F, $0041, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0020, $006E, $006F, $0077])), U([$004D, $0061, $0069, $006C, $0020, $0061, $0062, $002E, $017F, $0041, $0040, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0020, $006E, $006F, $0077]));
  { A boundary INSIDE a lead is a boundary of its own. The capitalizer's regex resumes one
    character after a failed start, so a sentence end or a line break inside a tag that sits
    in the lead of an earlier boundary still capitalises what follows it; steps 9 and 11
    jumped over the whole lead and missed it (found by review, 2026-09-16; as old as the
    capitalizers). The last one only reached it once U+2028 became lead whitespace. Measured
    against the reference; the byte-for-byte differential behind the fix is in spec sec.5.12. }
  Check('pp/sentence-end-inside-a-lead-tag', RenderPP(U([$0059, $0065, $0073, $0021, $0020, $003C, $0020, $0036, $002E, $0020, $0074, $0068, $0065, $006E, $0020, $003C, $0062, $003E, $004F, $004B, $003C, $002F, $0062, $003E])), U([$0059, $0065, $0073, $0021, $0020, $003C, $0020, $0036, $002E, $0020, $0054, $0068, $0065, $006E, $0020, $003C, $0062, $003E, $004F, $004B, $003C, $002F, $0062, $003E]));
  Check('pp/sentence-end-inside-an-attribute', RenderPP(U([$0044, $006F, $006E, $0065, $002E, $0020, $003C, $0069, $006D, $0067, $0020, $0061, $006C, $0074, $003D, $0022, $0048, $0065, $006C, $006C, $006F, $002E, $0020, $0077, $006F, $0072, $006C, $0064, $0022, $003E, $0020, $0032, $0030, $0032, $0034, $0020, $0077, $0061, $0073, $0020, $0067, $006F, $006F, $0064])), U([$0044, $006F, $006E, $0065, $002E, $0020, $003C, $0069, $006D, $0067, $0020, $0061, $006C, $0074, $003D, $0022, $0048, $0065, $006C, $006C, $006F, $002E, $0020, $0057, $006F, $0072, $006C, $0064, $0022, $003E, $0020, $0032, $0030, $0032, $0034, $0020, $0077, $0061, $0073, $0020, $0067, $006F, $006F, $0064]));
  Check('pp/line-break-inside-an-attribute', RenderPP(U([$006C, $0069, $006E, $0065, $0020, $006F, $006E, $0065, $000A, $003C, $0073, $0070, $0061, $006E, $0020, $0074, $0069, $0074, $006C, $0065, $003D, $0022, $0061, $000A, $0062, $0022, $003E, $0058, $003C, $002F, $0073, $0070, $0061, $006E, $003E])), U([$004C, $0069, $006E, $0065, $0020, $006F, $006E, $0065, $000A, $003C, $0073, $0070, $0061, $006E, $0020, $0074, $0069, $0074, $006C, $0065, $003D, $0022, $0061, $000A, $0042, $0022, $003E, $0058, $003C, $002F, $0073, $0070, $0061, $006E, $003E]));
  Check('pp/line-separator-lead-before-a-tag', RenderPP(U([$0065, $006E, $0064, $002E, $2028, $003C, $0061, $0020, $0074, $0069, $0074, $006C, $0065, $003D, $0022, $0078, $002E, $0020, $0079, $0022, $003E, $0032, $003C, $002F, $0061, $003E])), U([$0045, $006E, $0064, $002E, $2028, $003C, $0061, $0020, $0074, $0069, $0074, $006C, $0065, $003D, $0022, $0078, $002E, $0020, $0059, $0022, $003E, $0032, $003C, $002F, $0061, $003E]));
  Check('pp/combining-mark-is-a-word-char', RenderPP(U([$0078, $0020, $0301, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0063, $006F, $006D, $0020, $0079])), U([$0058, $0020, $0301, $0065, $0078, $0061, $006D, $0070, $006C, $0065, $002E, $0020, $0043, $006F, $006D, $0020, $0079]));
  Check('pp/connector-punct-before-abbreviation', RenderPP(U([$0078, $0020, $203F, $0442, $002E, $0434, $002E, $0020, $0079])), U([$0058, $0020, $203F, $0442, $002E, $0020, $0414, $002E, $0020, $0059]));
  Check('pp/punycode-tld-counts-code-points', RenderPP(U([$0073, $0065, $0065, $0020, $0073, $0069, $0074, $0065, $002E, $0078, $004E, $002D, $002D, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $0041, $0020, $006E, $006F, $0077])), U([$0053, $0065, $0065, $0020, $0073, $0069, $0074, $0065, $002E, $0078, $004E, $002D, $002D, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $0041, $0020, $006E, $006F, $0077]));
  Check('pp/punycode-tld-past-59-code-points', RenderPP(U([$0073, $0065, $0065, $0020, $0073, $0069, $0074, $0065, $002E, $0078, $004E, $002D, $002D, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $0041, $0020, $006E, $006F, $0077])), U([$0053, $0065, $0065, $0020, $0073, $0069, $0074, $0065, $002E, $0020, $0058, $004E, $002D, $002D, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $017F, $0041, $0020, $006E, $006F, $0077]));

  { The two branches of the abbreviation fold, pinned because the 2026-08-06 speed work
    added a fast path and a pre-filter that nothing in this suite could have caught.

    MatchesFoldedAt now folds an ASCII pair without going through the Unicode table, and
    ScanSingleAbbr rejects a candidate whose folded FIRST code point differs. Both were
    proved by exhaustive one-off runs, which the next refactor will not repeat. These are
    the two shapes where a wrong shortcut is observable, and the abbreviation is `st`:

      long s + t   folds to ST, so `st.` MATCHES across a non-ASCII/ASCII pair. An
                   ASCII-only fast path that short-circuited a mixed pair would miss it,
                   capitalize the next sentence, and uppercase the long s.
      sharp s + t  folds to SST. Its first code point is S, exactly like `st`'s, so the
                   pre-filter admits it -- and the full comparison must still reject it.
                   A pre-filter mistaken for a decision would shield this as an
                   abbreviation and leave `hello` lower-case.

    Measured against @spintax/core on 2026-08-06, both ways. }
  Check('pp/abbrev-folds-non-ascii-into-ascii', RenderPP(U([$017F, $0074, $002E, $0020, $0068, $0065, $006C, $006C, $006F])), U([$017F, $0074, $002E, $0020, $0068, $0065, $006C, $006C, $006F]));
  Check('pp/abbrev-prefilter-is-not-the-verdict', RenderPP(U([$00DF, $0074, $002E, $0020, $0068, $0065, $006C, $006C, $006F])), U([$0053, $0053, $0074, $002E, $0020, $0048, $0065, $006C, $006C, $006F]));
  { the control: same shape, no abbreviation, so the sentence DOES break }
  Check('pp/abbrev-control-not-an-abbrev', RenderPP(U([$0078, $0074, $002E, $0020, $0068, $0065, $006C, $006C, $006F])), U([$0058, $0074, $002E, $0020, $0048, $0065, $006C, $006C, $006F]));
end;

{ The placeholder scheme delimits with NUL, so input that already contains NUL meets the
  restore scanner head-on. Step 12 is now a single left-to-right pass rather than one
  StringReplace per key, and these pin that the change did not move behaviour.

  Measured against the reference. Two of them are worth reading twice:

  - a fake key in the input IS substituted when a real match happened to claim that
    number, and is left alone when no such key exists;
  - a mailto: run swallows a NUL and carries the fake key inside its own value, which the
    restore does NOT rescan -- so it survives literally. That is the reference's behaviour
    too, because it restores in insertion order and a leaked key is inserted after its own
    pass has already run. }
procedure TestNulInInput;
begin
  Check('nul/plain',            RenderPP('a'#0'b'), 'A'#0'b');
  Check('nul/lone',             RenderPP(#0), #0);
  Check('nul/pair',             RenderPP(#0#0), #0#0);
  Check('nul/unclosed',         RenderPP('unclosed '#0' tail'), 'Unclosed '#0' tail');
  { a real URL claims URL_0, so the fake key in the input resolves to it }
  Check('nul/fake-key-claimed',
        RenderPP(#0'URL_0'#0' x https://example.com'),
        'https://example.com x https://example.com');
  Check('nul/fake-key-claimed-after',
        RenderPP('https://example.com '#0'URL_0'#0),
        'https://example.com https://example.com');
  { no URL in the input, so no URL_0 key exists and nothing is substituted }
  Check('nul/fake-key-unclaimed',
        RenderPP(#0'FOO'#0' and '#0'URL_0'#0' end'),
        #0'FOO'#0' and '#0'URL_0'#0' end');
  { Before spintax-js#53 a mailto: run swallowed the #0 and carried the fake key inside
    its own value, so it survived to the output literally. The URI body now stops at #0,
    so the caller's token stays a token, names a key that genuinely exists, and the
    restore substitutes it. Re-measured against the reference after #53. }
  Check('nul/key-leaked-into-a-value',
        RenderPP('https://a.example.com then mailto:x@y.com'#0'URL_0'#0' end'),
        'https://a.example.com then mailto:x@y.comhttps://a.example.com end');
  Check('nul/key-leaked-no-such-key',
        RenderPP('see mailto:x@y.com'#0'URL_0'#0' end'),
        'See mailto:x@y.com'#0'URL_0'#0' end');
  { The two below are why step 12 keeps the reference-shaped restore for inputs
    carrying a #0. A caller-supplied token can name a key the shield really did
    mint, and the reference replaces EVERY occurrence of that key -- so the
    caller's own text is substituted too. A single left-to-right pass restores a
    different string here. Both cases were measured against the reference, and
    both fail if step 12 takes the fast path unconditionally. }
  Check('nul/caller-token-names-a-live-key',
        RenderPP('   tel:+1-555-0100'#0'ABBR_1'#0#0'NOPE_1'#0'! e.g.'),
        'tel:+1-555-0100e.g.'#0'NOPE_1'#0'! e.g.');
  Check('nul/caller-token-between-shields',
        RenderPP('http://x.io/p?q=1'#0'ABBR_1'#0#9'  e.g.'#0'DOM_3'#0#9),
        'http://x.io/p?q=1e.g. e.g.'#0'DOM_3'#0);
  { The one shape the guard does NOT cover, and it carries no #0 at all: two placeholders
    landing flush around caller text that spells a bare key name. Here "e.g. " and
    "mailto:x@y.io" both shield, leaving #0 ABBR_2 #0 URL_0 #0 URI_1 #0 -- and the closing
    delimiter of one token plus the opening delimiter of the next spell a THIRD occurrence
    of the URL_0 key, which the reference-shaped loop substitutes, destroying both real
    tokens. The fast pass tokenises left to right, consumes ABBR_2 whole, and never sees
    the forgery. We deliberately keep the fast pass's answer: the loop returns wreckage
    with raw sentinels in it. Measured against the reference (spintax-js#52). }
  Check('nul-free/forged-key-between-two-shields',
        RenderPP('https://a.io e.g. URL_0mailto:x@y.io'),
        'https://a.io e.g. URL_0mailto:x@y.io');
end;

{ Comma-joined #include targets, for comparing against a measured list. }
function Includes(const tmpl: string): string;
var ex: TExtractResult; i: Integer;
begin
  Result := '';
  ex := SpExtract(tmpl);
  try
    for i := 0 to ex.Includes.Count - 1 do
    begin
      if i > 0 then Result := Result + ',';
      Result := Result + ex.Includes[i];
    end;
  finally
    ex.Refs.Free; ex.Sets.Free; ex.Defs.Free; ex.Includes.Free;
  end;
end;

{ #include resolution is a HOST concern in both engines: with no resolver the directive
  survives rendering verbatim. The corpus covers #include under extract and validate, but
  has ZERO render cases for it, so the render-side behaviour is gated only here.

  Measured against the reference on 2026-07-22. The line-anchoring rules are the subtle
  part: an inline #include is not a directive, quotes are required, leading whitespace is
  allowed, and a CR-delimited line counts as a line -- which is why this doubles as a
  guard on the line-terminator rewrite. }
procedure TestIncludes;
begin
  Check('include/line-survives-render',
        RenderFirst('#include "frag"'#10'after'), '#include "frag"'#10'after');
  Check('include/inline-survives-render',
        RenderFirst('before #include "frag" inline'), 'before #include "frag" inline');
  Check('include/indented-survives-render',
        RenderFirst('   #include "frag"'#10'after'), '   #include "frag"'#10'after');
  { #set is stripped, #include is not -- only #set/#def are directives to remove. }
  Check('include/kept-while-set-is-stripped',
        RenderFirst('#set %v% = V'#10'#include "frag"'#10'%v%'), #10'#include "frag"'#10'V');

  Check('include/extract-line',      Includes('#include "frag"'#10'after'), 'frag');
  Check('include/extract-indented',  Includes('   #include "frag"'#10'after'), 'frag');
  { Inline is not line-anchored, so it is not a directive and not extracted. }
  Check('include/extract-inline-none', Includes('before #include "frag" inline'), '');
  { The target must be quoted. }
  Check('include/extract-unquoted-none', Includes('#include frag'#10'after'), '');
  { A CR-delimited line is a line: this also guards the line-terminator rewrite, since
    treating CR as ordinary text would make the whole input one line and lose the anchor. }
  Check('include/extract-after-CR',   Includes('x'#13'#include "frag"'#13'after'), 'frag');
  Check('include/CR-survives-render',
        RenderFirst('x'#13'#include "frag"'#13'after'), 'x'#13'#include "frag"'#13'after');
end;

{ include.unknown-target with a host slug list -- the verdict half of the anchor. A line the
  family does not call an include cannot be an unknown target, and the code is an ERROR, so
  getting the anchor wrong does not just mis-report a name, it calls a valid template
  invalid. }
function IncludeDiags(const tmpl: string): string;
var d: TSpDiagList; i: Integer; known: TStringList;
begin
  Result := '';
  known := TStringList.Create;
  known.Add('ok');
  try
    d := SpValidate(tmpl, 'en', known);
    try
      for i := 0 to d.Count - 1 do
      begin
        if i > 0 then Result := Result + ' ';
        Result := Result + d[i].Code + '/' + d[i].Severity;
      end;
    finally d.Free; end;
  finally known.Free; end;
end;

{ The exact anchor, which is

      /^[ \t]*#include[ \t\n\r\f\x0B]+"([^"]+)"[ \t\n\r\f\x0B]*$/gmu

  in the reference; the PHP core and the plugin apply the same rule spelled `\s` under /u,
  which may not be the same set for NBSP (see the unit's own note). This port used to read it as
  "#include at a line start, then the first quoted string on the line": looser on five
  shapes, stricter on one, and since include.unknown-target is an error the loose half moved
  VERDICTS -- parity-REQUIRED by spec §3, and invisible to a corpus that carries two plain
  #include cases.

  Every expectation below is the reference's answer, measured 2026-07-25, and the whole rule
  is measured over 86 419 include-shaped inputs by the differential in the commit that
  introduced it: 18 487 include-list and 15 758 verdict differences before, zero after.

  The subtle half is that the class holds \n and \r, so the gaps around the target may cross
  line terminators -- while U+2028/9 end a line for ^ and $ but are NOT whitespace, and an
  NBSP is not whitespace either (the reference writes the class out rather than trusting
  JavaScript's Unicode-aware \s, for exactly this parity). }
procedure TestIncludeAnchor;
const
  NBSP = {$IFDEF UNICODE} #$00A0 {$ELSE} #$C2#$A0 {$ENDIF};
  U2028 = {$IFDEF UNICODE} #$2028 {$ELSE} #$E2#$80#$A8 {$ENDIF};
begin
  { Rejected: anything after the closing quote that is not the rule's whitespace, no gap at
    all, an empty target, a longer keyword, a second quoted string, an unterminated quote. }
  Check('anchor/trailing-junk',     Includes('#include "frag" junk'), '');
  Check('anchor/no-gap',            Includes('#include"frag"'), '');
  Check('anchor/empty-target',      Includes('#include ""'), '');
  Check('anchor/longer-keyword',    Includes('#includes "frag"'), '');
  Check('anchor/second-quoted',     Includes('#include "frag" "ok"'), '');
  Check('anchor/unterminated',      Includes('#include "frag'), '');
  { NBSP is not in the class, on either side of the target. }
  Check('anchor/nbsp-gap',          Includes('#include' + NBSP + '"frag"'), '');
  Check('anchor/nbsp-tail',         Includes('#include "frag"' + NBSP), '');

  { Accepted: every member of the class as a gap, including the terminators -- which is the
    one shape the old rule was too STRICT to see, because it cannot be read line by line. }
  Check('anchor/newline-gap',       Includes('#include'#10'"frag"'), 'frag');
  Check('anchor/crlf-gap',          Includes('#include'#13#10'"frag"'), 'frag');
  Check('anchor/tab-gap',           Includes('#include'#9'"frag"'), 'frag');
  Check('anchor/trailing-spaces',   Includes('#include "frag"   '), 'frag');
  Check('anchor/trailing-formfeed', Includes('#include "frag"'#12), 'frag');
  Check('anchor/tail-then-newline', Includes('#include "frag" '#10'after'), 'frag');
  { U+2028 is not whitespace but IS a line end, so $ matches before it. }
  Check('anchor/u2028-tail',        Includes('#include "frag"' + U2028 + 'x'), 'frag');
  { The target is [^"]+, so it may hold spaces. }
  Check('anchor/target-with-space', Includes('#include "my frag"'), 'my frag');

  { A match may swallow the line starts inside it, and those are no longer ^ positions: the
    reference scans with /g and resumes at the match end. Retrying them finds a SECOND
    include here, because the quotes line up again from the swallowed line -- one target in
    the family, two here, and with a slug list that is a verdict. Measured: the reference
    reports exactly `a` + LF + `#include `. }
  Check('anchor/match-swallows-the-next-line-start',
        Includes('#include "a'#10'#include "   '#10'b"'#10), 'a'#10'#include ');

  { The verdict half: the rejected shapes are VALID templates, the accepted ones report an
    unknown target. This is the parity that was broken. }
  Check('anchor/verdict-trailing-junk', IncludeDiags('#include "frag" junk'), '');
  Check('anchor/verdict-longer-keyword', IncludeDiags('#includes "frag"'), '');
  Check('anchor/verdict-no-gap',        IncludeDiags('#include"frag"'), '');
  Check('anchor/verdict-newline-gap',   IncludeDiags('#include'#10'"frag"'),
        'include.unknown-target/error');
  Check('anchor/verdict-known-target',  IncludeDiags('#include "ok"'), '');

  { A slug is a HOST identifier, so it is compared exactly -- unlike every variable name this
    unit reports, which is case-folded. TStringList.IndexOf ignores case, which made
    `#include "OK"` valid against a list holding only `ok`, and collapsed two distinct
    targets into one. Measured against the reference 2026-07-25; the 86 419-case anchor
    corpus could not see it, because every target in it matched the slug list in case. }
  Check('anchor/case-target-differs',   IncludeDiags('#include "OK"'),
        'include.unknown-target/error');
  Check('anchor/case-target-differs-2', IncludeDiags('#include "Ok"'),
        'include.unknown-target/error');
  Check('anchor/case-dedup-keeps-both', Includes('#include "a"'#10'#include "A"'), 'a,A');
  Check('anchor/case-dedup-same-once',  Includes('#include "a"'#10'#include "a"'), 'a');
  { Non-ASCII too: a locale-aware IndexOf folds Cyrillic as happily as ASCII. }
  Check('anchor/case-dedup-cyrillic',
        Includes('#include "путь"'#10'#include "ПУТЬ"'), 'путь,ПУТЬ');
end;

{ ─── #include resolution ─────────────────────────────────────────────────────
  The corpus schema has no include-resolution field at all, so every line below is the only
  gate on it. Expectations are MEASURED against @spintax/core 2026-07-25 with a matching
  resolver, and the whole surface is measured by the differential recorded in the commit
  that added the seam: 52 cases, 48 of them different when the seam is left nil. }

type
  { The host half of the seam. Exact-match lookup, like the family: a slug is an identifier,
    not a variable name. }
  TMapResolver = class(TSpIncludeResolver)
  private
    FRefs, FTexts: TStringList;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Put(const Ref, Text: string);
    function Resolve(const Ref: string; out Text: string): Boolean; override;
  end;

constructor TMapResolver.Create;
begin
  inherited Create;
  FRefs := TStringList.Create;
  FTexts := TStringList.Create;
end;

destructor TMapResolver.Destroy;
begin
  FRefs.Free; FTexts.Free;
  inherited Destroy;
end;

procedure TMapResolver.Put(const Ref, Text: string);
begin
  FRefs.Add(Ref); FTexts.Add(Text);
end;

function TMapResolver.Resolve(const Ref: string; out Text: string): Boolean;
var i: Integer;
begin
  for i := 0 to FRefs.Count - 1 do
    if FRefs[i] = Ref then begin Text := FTexts[i]; Exit(True); end;
  Result := False;
end;

var
  GResolver: TMapResolver;   { built once by TestIncludeResolver }

{ Render with the shared template set. Depth 0 = the engine's default; Resolve = False
  leaves the seam nil, which must reproduce the pre-seam behaviour exactly. }
function RenderInc(const tmpl: string; UseResolver: Boolean; Depth: Integer;
  PostProcess: Boolean): string;
var ctx: TSpContext; vars: TStrMap;
begin
  ctx := Default(TSpContext);
  vars := TStrMap.Create;
  vars.Add('rt', 'RT');
  ctx.Vars := vars;
  ctx.Locale := 'en';
  ctx.PostProcess := PostProcess;
  ctx.Rng := TFirstRng.Create;
  if UseResolver then ctx.IncludeResolver := GResolver;
  ctx.MaxIncludeDepth := Depth;
  try
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free; vars.Free;
  end;
end;

function Inc_(const tmpl: string): string;
begin
  Result := RenderInc(tmpl, True, 0, False);
end;

procedure TestIncludeResolver;
begin
  GResolver := TMapResolver.Create;
  try
    GResolver.Put('plain',       'child text');
    GResolver.Put('withset',     '#set %c% = CHILD'#10'[%c%]');
    GResolver.Put('usesparent',  'p is %p%');
    GResolver.Put('usesruntime', 'rt is %rt%');
    GResolver.Put('d1', 'L1'#10'#include "d2"');
    GResolver.Put('d2', 'L2'#10'#include "d3"');
    GResolver.Put('d3', 'L3'#10'#include "d4"');
    GResolver.Put('d4', 'L4'#10'#include "d5"');
    GResolver.Put('d5', 'L5');
    GResolver.Put('self', 'S'#10'#include "self"'#10'E');
    GResolver.Put('a', 'A'#10'#include "b"');
    GResolver.Put('b', 'B'#10'#include "a"');
    GResolver.Put('dupA', 'D'#10'#include "plain"');
    GResolver.Put('dupB', 'D'#10'#include "plain"');
    GResolver.Put('neutral', SpNeutralize('{a|b}'));

    { nil resolver -- the v0.2.2 behaviour, and the reference's with no resolver supplied. }
    Check('inc/no-resolver-leaves-the-line',
          RenderInc('#include "plain"', False, 0, False), '#include "plain"');

    Check('inc/basic', Inc_('#include "plain"'), 'child text');

    { A child is a document of its own: the parent's #set is NOT in its scope, and its own
      #set does not leak back. This is the row a host that splices raw text gets wrong. }
    Check('inc/child-cannot-see-parent-macro',
          Inc_('#set %p% = PARENT'#10'#include "usesparent"'#10'[%p%]'),
          #10'p is %p%'#10'PARENT');
    Check('inc/parent-cannot-see-child-macro',
          Inc_('#include "withset"'#10'[%c%]'), #10'CHILD'#10'%c%');
    { ...but the runtime context IS inherited. }
    Check('inc/child-sees-runtime-context', Inc_('#include "usesruntime"'), 'rt is RT');

    { Unknown target, a cycle, and running past the depth cap are all lenient: empty string,
      never an error. Cycles are keyed on the ref STRING. }
    Check('inc/unknown-target-is-empty', Inc_('#include "nosuch"'), '');
    Check('inc/self-cycle', Inc_('#include "self"'), 'S'#10#10'E');
    Check('inc/mutual-cycle', Inc_('#include "a"'), 'A'#10'B'#10);
    { Two refs to the same TEXT are not a cycle -- the engine has no template identity
      beyond the ref, so both expand. }
    Check('inc/aliases-are-not-a-cycle',
          Inc_('#include "dupA"'#10'#include "dupB"'),
          'D'#10'child text'#10'D'#10'child text');
    Check('inc/depth-cap-3', RenderInc('#include "d1"', True, 3, False), 'L1'#10'L2'#10'L3'#10);
    Check('inc/depth-cap-default', Inc_('#include "d1"'), 'L1'#10'L2'#10'L3'#10'L4'#10'L5');

    { A child is author markup, so the sentinel strip runs on it: a neutralized value
      embedded in a TEMPLATE is removed, not restored. Neutralized data belongs in the
      runtime context, which is the trust model (spec §6) -- pinned because the opposite is
      the intuitive guess. }
    Check('inc/child-markup-is-sanitised', Inc_('#include "neutral"'), 'a|b');

    { Post-process runs ONCE, over the assembled document, so it sees across the seam:
      `hello.` capitalises the child's first word. }
    Check('inc/postprocess-crosses-the-seam',
          RenderInc('hello.'#10'#include "plain"', True, 0, True), 'Hello.'#10'Child text');

    { The anchor and the resolver agree: what is not an include is not substituted. }
    Check('inc/not-an-include-is-not-resolved',
          Inc_('#include "plain" junk'), '#include "plain" junk');
  finally
    GResolver.Free;
  end;
end;

{ Diagnostic codes+severities, space-joined, with a host-declared variable list. }
function Diags(const tmpl: string; const known: array of string): string;
var d: TSpDiagList; i: Integer; kv: TStringList;
begin
  kv := nil;
  if Length(known) > 0 then
  begin
    kv := TStringList.Create;
    for i := 0 to High(known) do kv.Add(known[i]);
  end;
  try
    Result := '';
    d := SpValidate(tmpl, 'en', nil, kv);
    try
      for i := 0 to d.Count - 1 do
      begin
        if i > 0 then Result := Result + ' ';
        Result := Result + d[i].Code + '/' + d[i].Severity;
      end;
    finally
      d.Free;
    end;
  finally
    kv.Free;
  end;
end;

{ KnownVariables: names the host promises to supply at render time. No fixture can carry
  them -- the corpus schema has no such field, and grep confirms the string appears in no
  fixture -- so this is the only gate.

  Measured against the reference on 2026-07-22. The severity matters as much as the code:
  an unresolved %var% is a WARNING and must never become an error, or a host that renders
  with runtime variables would see its templates called invalid. }
procedure TestKnownVariables;
begin
  Check('knownvars/undeclared-warns',   Diags('%foo%', []),        'variable.undefined/warning');
  Check('knownvars/declared-silent',    Diags('%foo%', ['foo']),   '');
  Check('knownvars/other-name-warns',   Diags('%foo%', ['bar']),   'variable.undefined/warning');
  { A definition wins on its own; the list is not needed for it. }
  Check('knownvars/set-defined',        Diags('#set %foo% = 1'#10'%foo%', ['bar']), '');
  Check('knownvars/def-defined',        Diags('#def %foo% = 1'#10'%foo%', ['bar']), '');
  { Conditionals reference variables too, and obey the same list. }
  Check('knownvars/cond-undeclared',    Diags('{?foo?a|b}', ['bar']), 'variable.undefined/warning');
  Check('knownvars/cond-declared',      Diags('{?foo?a|b}', ['foo']), '');
  Check('knownvars/negated-cond',       Diags('{?!foo?a}', ['foo']),  '');
  { Matching is case-insensitive in BOTH directions -- measured, not assumed. }
  Check('knownvars/upper-reference',    Diags('%FOO%', ['foo']), '');
  Check('knownvars/upper-declaration',  Diags('%foo%', ['FOO']), '');
end;

function RenderIn(const tmpl, locale: string): string;
var ctx: TSpContext;
begin
  ctx := Default(TSpContext);
  ctx.Locale := locale;
  ctx.PostProcess := False;
  ctx.Rng := TFirstRng.Create;
  try
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free;
  end;
end;

{ spintax-js#85: no space between a mark and what closes the quotation or aside it ends. A
  quote closes by what follows the WHOLE run -- a list -- not by its shape. ASCII cases only;
  the guillemet and curly-quote cases are in the corpus. }
procedure TestClosers;
begin
  Check('closer/quote-comma',    RenderPP('he asked "is it?", then left'),   'He asked "is it?", then left');
  Check('closer/bracket',        RenderPP('(see above.) next'),              '(see above.) next');
  Check('closer/end-of-text',    RenderPP('it is "the best."'),              'It is "the best."');
  Check('closer/self-closing',   RenderPP('<input value="yes,"/>'),          '<input value="yes,"/>');
  { A word after the quote: it opens the next one, and keeps its space. }
  Check('closer/opener-spaced',  RenderPP('is it?"next" one'),               'Is it? "next" one');
  { `(` is not on the follower list. }
  Check('closer/paren-not-listed', RenderPP('is it?"(x)" one'),              'Is it? "(x)" one');
  { A run is read whole: an apostrophe then a double quote, then a space -- the run closes. }
  Check('closer/quote-run',      RenderPP('end.''" next'),                   'End.''" next');
end;

{ Permutation <config> and plural fallbacks. The corpus schema has no field for either,
  so nothing else asserts them.

  Every expectation below was MEASURED against the reference (@spintax/core dist, node)
  on 2026-07-22, not derived from this port -- which currently agrees on all of them. The
  point is to keep it that way. The CJK-separator and Arabic cases (and TestClosers above)
  were measured the same way on 2026-10-03, against @spintax/core 0.11.0.

  Permutation results are made order-independent by using identical elements, so they do
  not depend on RNG selection, which is not comparable across engines anyway. }
procedure TestPermutationConfig;
begin
  Check('perm/default-sep',      RenderIn('[a|a|a]', ''),                             'a a a');
  Check('perm/sep',              RenderIn('[<sep=", ">a|a|a]', ''),                   'a, a, a');
  Check('perm/sep-and-lastsep',  RenderIn('[<sep=", " lastsep=" and ">a|a|a]', ''),   'a, a and a');
  Check('perm/sep-empty',        RenderIn('[<sep="">a|a|a]', ''),                     'aaa');
  Check('perm/minsize-maxsize',  RenderIn('[<minsize=2 maxsize=2>a|a|a]', ''),        'a a');
  Check('perm/maxsize-1',        RenderIn('[<maxsize=1>a|a|a]', ''),                  'a');
  { Clamped to the element count rather than padding or failing. }
  Check('perm/minsize-over',     RenderIn('[<minsize=5>a|a|a]', ''),                  'a a a');
  { Zero is clamped up to one, not down to empty. }
  Check('perm/maxsize-0',        RenderIn('[<maxsize=0>a|a|a]', ''),                  'a');
  { An unrecognised key is NOT config: the whole <...> stays content and is repeated per
    element. Easy to "fix" into silently dropping it -- the reference does not. }
  Check('perm/unknown-key',      RenderIn('[<bogus=1>a|a|a]', ''),                    'abogus=1abogus=1a');
  { spintax-js#87: a separator whose letters are all Han/kana joins bare; Hangul and a mixed
    separator keep the padding. UTF-8 bytes, because this file stays pure ASCII:
    U+548C, U+20000 (outside the BMP, which the corpus lacks), U+BC0F. }
  Check('perm/sep-han-bare',     RenderIn('[<sep="'#$E5#$92#$8C'">a|a]', ''),         'a'#$E5#$92#$8C'a');
  Check('perm/sep-astral-han',   RenderIn('[<sep="'#$F0#$A0#$80#$80'">a|a]', ''),     'a'#$F0#$A0#$80#$80'a');
  Check('perm/sep-hangul',       RenderIn('[<sep="'#$EB#$B0#$8F'">a|a]', ''),         'a '#$EB#$B0#$8F' a');
  Check('perm/sep-mixed',        RenderIn('[<sep="and'#$E5#$92#$8C'">a|a]', ''),      'a and'#$E5#$92#$8C' a');
  { A non-ASCII separator that is not a letter (U+2014 EM DASH) is not padded -- the old
    byte test counted any non-ASCII byte as a letter and padded it, unlike the reference. }
  Check('perm/sep-em-dash',      RenderIn('[<sep="'#$E2#$80#$94'">a|a]', ''),         'a'#$E2#$80#$94'a');
  { spintax-js#90: a proclitic attaches by LANGUAGE and to a letter of ITS script -- the
    crossings the corpus does not build. Measured against @spintax/core 0.12.0 on 2026-10-06.
    U+0648 waw, U+0641 fa, U+0651 shadda, U+0628 beh, U+05D0 alef, U+05D1 bet, U+05D5 vav. }
  Check('perm/sep-vav-under-ar',      RenderIn('[<lastsep="'#$D7#$95'">'#$D7#$90'|'#$D7#$90']', 'ar'),
        #$D7#$90' '#$D7#$95' '#$D7#$90);
  Check('perm/sep-waw-under-he',      RenderIn('[<lastsep="'#$D9#$88'">'#$D8#$A8'|'#$D8#$A8']', 'he'),
        #$D8#$A8' '#$D9#$88' '#$D8#$A8);
  Check('perm/sep-waw-before-hebrew', RenderIn('[<lastsep="'#$D9#$88'">'#$D7#$90'|'#$D7#$90']', 'ar'),
        #$D7#$90' '#$D9#$88' '#$D7#$90);
  Check('perm/sep-vav-before-arabic', RenderIn('[<lastsep="'#$D7#$95'">'#$D8#$A8'|'#$D8#$A8']', 'he'),
        #$D8#$A8' '#$D7#$95' '#$D8#$A8);
  { Two code points: not the proclitic, and not all letters either -- passes through as written. }
  Check('perm/sep-waw-shadda',        RenderIn('[<lastsep="'#$D9#$88#$D9#$91'">'#$D8#$A8'|'#$D8#$A8']', 'ar'),
        #$D8#$A8#$D9#$88#$D9#$91#$D8#$A8);
  Check('perm/sep-fa-doubled',        RenderIn('[<lastsep="'#$D9#$81#$D9#$81'">'#$D8#$A8'|'#$D8#$A8']', 'ar'),
        #$D8#$A8' '#$D9#$81#$D9#$81' '#$D8#$A8);
  Check('perm/sep-waw-upper-locale',  RenderIn('[<lastsep="'#$D9#$88'">'#$D8#$A8'|'#$D8#$A8']', 'AR-EG'),
        #$D8#$A8' '#$D9#$88#$D8#$A8);
  { The next element is read TRIMMED and RENDERED. Source spaces are already gone at parse;
    a one-space spin renders a space that only the assembly's trim removes, so that one gates
    the trim. }
  Check('perm/sep-waw-element-spaces', RenderIn('[<lastsep="'#$D9#$88'">  '#$D8#$A8'|  '#$D8#$A8']', 'ar'),
        #$D8#$A8' '#$D9#$88#$D8#$A8);
  Check('perm/sep-waw-rendered-space', RenderIn('[<lastsep="'#$D9#$88'">{ }'#$D8#$A8'|{ }'#$D8#$A8']', 'ar'),
        #$D8#$A8' '#$D9#$88#$D8#$A8);
  Check('perm/sep-waw-element-spin',  RenderIn('[<lastsep="'#$D9#$88'">{'#$D8#$A8'}|{'#$D8#$A8'}]', 'ar'),
        #$D8#$A8' '#$D9#$88#$D8#$A8);
  Check('perm/sep-waw-every-join',    RenderIn('[<sep="'#$D9#$88'">'#$D8#$A8'|'#$D8#$A8'|'#$D8#$A8']', 'ar'),
        #$D8#$A8' '#$D9#$88#$D8#$A8' '#$D9#$88#$D8#$A8);
  Check('perm/sep-vav-he-IL',         RenderIn('[<lastsep="'#$D7#$95'">'#$D7#$91'|'#$D7#$91']', 'he-IL'),
        #$D7#$91' '#$D7#$95#$D7#$91);
end;

{ Only the LENIENT paths live here. The Slavic bucket rules are already gated by 37 corpus
  cases, so repeating them would add no coverage -- and would put non-ASCII literals in this
  file, whose bytes each compiler's source-encoding rules would then get a vote on. This
  source stays pure ASCII on purpose. }
procedure TestPluralFallbacks;
begin
  Check('plural/en-1',           RenderIn('{plural 1: item|items}', ''),   'item');
  Check('plural/en-2',           RenderIn('{plural 2: item|items}', ''),   'items');
  Check('plural/en-0',           RenderIn('{plural 0: item|items}', ''),   'items');
  { Negative counts take the singular bucket; decimals are not integers, so they fall to
    the empty result -- the same as a non-numeric count. }
  Check('plural/negative',       RenderIn('{plural -1: item|items}', ''),  'item');
  Check('plural/decimal',        RenderIn('{plural 1.5: item|items}', ''), '');
  Check('plural/non-numeric',    RenderIn('{plural x: item|items}', ''),   '');
  Check('plural/empty-forms',    RenderIn('{plural 2: |}', ''),            '');
  { Wrong arity for the locale renders the block verbatim in FULLWIDTH braces, the
    engine's leniency marker -- it must not throw and must not guess a bucket. }
  Check('plural/arity-1-form',   RenderIn('{plural 5: item}', ''),
        FullwidthBrace(True) + 'plural 5: item' + FullwidthBrace(False));
  Check('plural/arity-3-in-en',  RenderIn('{plural 5: a|b|c}', ''),
        FullwidthBrace(True) + 'plural 5: a|b|c' + FullwidthBrace(False));
  { spintax-js#88: Arabic takes six forms in CLDR order -- the boundaries the corpus does not
    reach (1000, a region subtag) next to the ones it does. }
  Check('plural/ar-0',           RenderIn('{plural 0: z|o|t|f|m|x}', 'ar'),     'z');
  Check('plural/ar-2',           RenderIn('{plural 2: z|o|t|f|m|x}', 'ar'),     't');
  Check('plural/ar-10',          RenderIn('{plural 10: z|o|t|f|m|x}', 'ar'),    'f');
  Check('plural/ar-11',          RenderIn('{plural 11: z|o|t|f|m|x}', 'ar'),    'm');
  Check('plural/ar-102',         RenderIn('{plural 102: z|o|t|f|m|x}', 'ar'),   'x');
  Check('plural/ar-1000',        RenderIn('{plural 1000: z|o|t|f|m|x}', 'ar'),  'x');
  Check('plural/ar-EG-minus-2',  RenderIn('{plural -2: z|o|t|f|m|x}', 'ar-EG'), 't');
  { Low(Integer): Abs of it does not fit an Integer. 2147483648 mod 100 = 48 -> many. }
  Check('plural/ar-low-integer', RenderIn('{plural -2147483648: z|o|t|f|m|x}', 'ar'), 'm');
  Check('plural/ru-low-integer', RenderIn('{plural -2147483648: a|b|c}', 'ru'),       'c');
  Check('plural/ar-two-forms',   RenderIn('{plural 5: a|b}', 'ar'),
        FullwidthBrace(True) + 'plural 5: a|b' + FullwidthBrace(False));
  { #8: a count past 32 bits raised EConvertError out of SpRender. The reference reads the
    count as a JavaScript double; every expected value here is @spintax/core's. }
  Check('plural/ru-2^31',        RenderIn('{plural 2147483648: a|b|c}', 'ru'), 'c');
  Check('plural/en-2^53+1',      RenderIn('{plural 9007199254740993: p|q}', 'en'), 'q');
  Check('plural/en-20-digits',   RenderIn('{plural 99999999999999999999: p|q}', 'en'), 'q');
  { past Int64, exact as a double, remainder 4 }
  Check('plural/ru-past-int64',  RenderIn('{plural 9223372036854779904: a|b|c}', 'ru'), 'b');
  { 2^62 - 2^9 - 2^8: halfway between the doubles ...6880 and ...7392, rounds to the even
    one (...6880, many); rounding the tie up would give ...7392, few }
  Check('plural/ru-tie-to-even', RenderIn('{plural 4611686018427387136: a|b|c}', 'ru'), 'c');
  { (2^53 - 1) * 2^971 is the largest double; half its step above it is Infinity, whose NaN
    remainders fail every test: many / other. One below the halfway point is still finite. }
  Check('plural/ar-below-inf',   RenderIn('{plural 1797693134862315807937289714053034150799341327100378269361737789804449682927647509466490179775872070963302864166928879109465555478519404026306574886715058206819089020007083836762738548458177115317644757302700698555713669596228429148198608349364752927190741684443655107043427115596995080930428801779041744977' + '91: z|o|t|f|m|x}', 'ar'), 'm');
  Check('plural/ar-inf',         RenderIn('{plural 1797693134862315807937289714053034150799341327100378269361737789804449682927647509466490179775872070963302864166928879109465555478519404026306574886715058206819089020007083836762738548458177115317644757302700698555713669596228429148198608349364752927190741684443655107043427115596995080930428801779041744977' + '92: z|o|t|f|m|x}', 'ar'), 'x');
  Check('plural/ru-400-nines',   RenderIn('{plural ' + StringOfChar('9', 400) + ': a|b|c}', 'ru'), 'c');
  Check('plural/en-400-nines',   RenderIn('{plural -' + StringOfChar('9', 400) + ': p|q}', 'en'), 'q');
  Check('plural/en-leading-zeros', RenderIn('{plural 0000000000000000000001: p|q}', 'en'), 'p');
  { The same parse in the permutation config: a size past 32 bits is clamped to the element
    count, so it renders as that count. }
  Check('perm/minsize-past-32-bits', RenderIn('[<minsize=99999999999>a|b|c]', 'en'),
        RenderIn('[<minsize=3>a|b|c]', 'en'));
  Check('perm/maxsize-past-32-bits', RenderIn('[<minsize=1;maxsize=99999999999>a|b|c]', 'en'),
        RenderIn('[<minsize=1;maxsize=3>a|b|c]', 'en'));

end;

{ Best-effort source position of the first diagnostic with a given code, as
  "severity @line:col..endline:endcol". No fixture can express positions (the corpus gates
  code+severity only), so this is the only gate. Columns count CODE POINTS. Codes and
  severities are asserted too, to prove locating a finding never changed its verdict. }
{ How MANY diagnostics carry a code. DiagPos answers WHERE the first one is and stops,
  which cannot express "one per definition" -- a mutation reporting once passed it. }
{ Every diagnostic code in order, comma-joined -- the multiset AND the order the corpus
  and the family compare. }
function DiagCodes(const tmpl, locale: string): string;
var d: TSpDiagList; i: Integer;
begin
  Result := '';
  d := SpValidate(tmpl, locale, nil, nil);
  try
    for i := 0 to d.Count - 1 do
    begin
      if Result <> '' then Result := Result + ',';
      Result := Result + d[i].Code;
    end;
  finally d.Free; end;
end;

function DiagCount(const tmpl, locale, code: string): Integer;
var d: TSpDiagList; i: Integer;
begin
  Result := 0;
  d := SpValidate(tmpl, locale, nil, nil);
  try
    for i := 0 to d.Count - 1 do
      if d[i].Code = code then Inc(Result);
  finally d.Free; end;
end;

{ Verdict and diagnostics in one answer -- "valid: code/severity code/severity" -- because
  the point of a WARNING is that it does not move the verdict, and a helper that returned
  only the codes could not tell that half from a lucky pass. }
function DiagsIn(const tmpl, locale: string): string;
var d: TSpDiagList; i: Integer; verdict, codes: string;
begin
  verdict := 'valid'; codes := '';
  d := SpValidate(tmpl, locale, nil, nil);
  try
    for i := 0 to d.Count - 1 do
    begin
      if d[i].Severity = 'error' then verdict := 'invalid';
      if codes <> '' then codes := codes + ' ';
      codes := codes + d[i].Code + '/' + d[i].Severity;
    end;
  finally d.Free; end;
  Result := verdict + ': ' + codes;
end;

{ EVERY position carrying a code, "severity @line:col..endline:endcol" joined by '; '.
  DiagPos answers where the FIRST one is and stops, which cannot see a second finding
  reported at the first one's coordinates. }
function DiagPosAll(const tmpl, locale, code: string): string;
var d: TSpDiagList; i: Integer;
begin
  Result := '';
  d := SpValidate(tmpl, locale, nil, nil);
  try
    for i := 0 to d.Count - 1 do
      if d[i].Code = code then
      begin
        if Result <> '' then Result := Result + '; ';
        Result := Result + Format('%s @%d:%d..%d:%d',
          [d[i].Severity, d[i].Line, d[i].Column, d[i].EndLine, d[i].EndColumn]);
      end;
  finally d.Free; end;
end;

{ plural.locale-missing (spintax-js#65).

  Validation files no arity VERDICT without a locale, on purpose. Rendering has no such
  choice: it resolves against the 2-form default, so a 3-form block with no locale reaches
  finished text as the fullwidth-brace fallback -- which is how a pipeline shipped unrendered
  plural blocks into ~1000 live articles. The warning is the seam between those two truths.

  The corpus carries ONE case of this (`validate/plural-no-locale-arity-mismatch-warns`),
  and it can only pin that the warning IS emitted: expected diagnostics are matched as a
  SUBSET, so absence is not expressible there. Every mirror rule below -- a 2-form block
  staying silent, a locale replacing the warning with the real verdict, the nested-brackets
  guard -- exists only here, which is where the other four engines put theirs too.

  MEASURED against the reference (@spintax/core dist 0.4.0, node) on 2026-08-18, case for
  case, not derived from this port. }
procedure TestPluralLocaleMissing;
begin
  Check('locale-missing/3-forms-no-locale', DiagsIn('{plural 3: a|b|c}', ''),
        'valid: plural.locale-missing/warning');
  { The mirror the corpus cannot state: at the default form count there is nothing to warn
    about, because the default resolves the block. }
  Check('locale-missing/2-forms-silent',    DiagsIn('{plural 3: a|b}', ''),   'valid: ');
  { One form is not two either -- the check is "not the default", not "more than the
    default". }
  Check('locale-missing/1-form-warns',      DiagsIn('{plural 5: item}', ''),
        'valid: plural.locale-missing/warning');

  { Any locale replaces the warning with the real verdict: nothing for ru, an ERROR for en. }
  Check('locale-missing/ru-is-silent',      DiagsIn('{plural 3: a|b|c}', 'ru'), 'valid: ');
  Check('locale-missing/en-is-arity-error', DiagsIn('{plural 3: a|b|c}', 'en'),
        'invalid: plural.arity/error');
  { A non-empty locale that normalizes to nothing is no locale at all -- the guard is on the
    NORMALIZED base, and it governs the warning exactly as it governs the arity check. }
  Check('locale-missing/unnormalizable',    DiagsIn('{plural 1: a|b|c}', '_en'),
        'valid: plural.locale-missing/warning');

  { A structurally broken block reports only that: the nested-brackets branch leaves the
    block, and the new check inherits that guard rather than inventing a second problem. }
  Check('locale-missing/nested-brackets-only', DiagsIn('{plural 3: {a|b}|c|d}', ''),
        'invalid: plural.nested-brackets/error');
  { A macro count does NOT leave the block, in the reference and here: both findings are
    reported, in this order. }
  Check('locale-missing/count-macro-too',
        DiagsIn('#set %n% = {a|b}'#10'{plural %n%: a|b|c}', ''),
        'invalid: plural.count-macro/error plural.locale-missing/warning');
  { Every block is judged on its own -- the 2-form one stays silent next to a warning. }
  Check('locale-missing/per-block',
        DiagsIn('{plural 1: a|b} and {plural 2: x|y|z}', ''),
        'valid: plural.locale-missing/warning');

  { Positions, because the plural diagnostics now walk them with resumed cursors instead of
    rescanning the document per finding (2000 blocks in 102 KB: 1460 ms before, 10 ms after).
    A resumed walk is where a second finding can come out at the first one's COORDINATES, so
    both are pinned, on different lines and at different columns. What this cannot see is the
    walk's cost -- see the note on the next pair. }
  Check('locale-missing/positions',
        DiagPosAll('{plural 3: a|b|c}'#10'x'#10'y {plural 3: a|b|c}', '',
                   'plural.locale-missing'),
        'warning @1:1..1:9; warning @3:3..3:11');

  { Two findings on ONE block, over two blocks: count-macro and the arity-family diagnostic
    share an anchor. Read this pair for what it is -- COORDINATES for a shape the checks
    above do not build, and nothing more. It would pass just as well against the single
    shared cursor it was written for, because asking a cursor for an offset it has already
    passed restarts the walk and still answers correctly; the defect there was cost, 523 ms
    against 11 ms on 2000 such blocks, and no assertion in this file can see that. The cost
    lives in spec sec.5.5, measured. Found by Codex review, 2026-08-18. }
  Check('locale-missing/two-per-block-macro-positions',
        DiagPosAll('#set %n% = {a|b}'#10'{plural %n%: a|b|c}'#10'x {plural %n%: a|b|c}', '',
                   'plural.count-macro'),
        'error @2:1..2:9; error @3:3..3:11');
  Check('locale-missing/two-per-block-warning-positions',
        DiagPosAll('#set %n% = {a|b}'#10'{plural %n%: a|b|c}'#10'x {plural %n%: a|b|c}', '',
                   'plural.locale-missing'),
        'warning @2:1..2:9; warning @3:3..3:11');
  { count-macro is one per tainted REFERENCE, a repeated name counted each time
    (spintax-js#73, pinned by the corpus through diagnosticCount since #74). The corpus gates
    the count; this pins what it cannot -- that every copy carries the block's coordinates,
    on a second block too, since only the first of each block goes through the cursor. An
    untainted reference in the same slot adds nothing. }
  Check('count-macro/per-reference-positions',
        DiagPosAll('#set %m0% = {a|b}'#10'#set %m1% = {c|d}'#10'#def %p% = 1'#10 +
                   '{plural %m0% %p% %m1% %m0%: one|two}'#10'x {plural %m1%: one|two}', 'en',
                   'plural.count-macro'),
        'error @4:1..4:9; error @4:1..4:9; error @4:1..4:9; error @5:3..5:11');

  { The two shapes that made the raw count wrong, now counted the way the renderer counts:
    variables expanded first, then split. They were pinned here on 2026-08-18 with the
    OPPOSITE expectations and a comment saying a family fix should surface as a failure
    rather than as silence -- which is exactly what happened when spintax-js#66 landed a day
    later. The render checks beside each verdict are the point: the verdict now agrees with
    what the engine does with the same template, and it did not before. }
  Check('locale-missing/expanded-forms-grown-by-a-def',
        DiagsIn('#def %tail% = few|many'#10'{plural 2: one|%tail%}', ''),
        'valid: plural.locale-missing/warning');
  Check('locale-missing/expanded-forms-grown-by-a-def renders unresolved',
        RenderIn('#def %tail% = few|many'#10'{plural 2: one|%tail%}', ''),
        #10 + FullwidthBrace(True) + 'plural 2: one|few|many' + FullwidthBrace(False));
  Check('locale-missing/expanded-forms-whole-list-in-a-def',
        DiagsIn('#def %forms% = one|many'#10'{plural 2: %forms%}', ''), 'valid: ');
  Check('locale-missing/expanded-forms-whole-list-in-a-def renders fine',
        RenderIn('#def %forms% = one|many'#10'{plural 2: %forms%}', ''), #10'many');

  { The claim in the warning, checked against the ENGINE rather than asserted: the block
    really does fail to resolve at the default, and really does resolve once the locale
    arrives. Without this pair the warning could go on being emitted after a render change
    had made it false. }
  Check('locale-missing/render-leaves-it-unresolved', RenderIn('{plural 3: a|b|c}', ''),
        FullwidthBrace(True) + 'plural 3: a|b|c' + FullwidthBrace(False));
  Check('locale-missing/render-with-locale-resolves', RenderIn('{plural 3: a|b|c}', 'ru'), 'b');
end;

{ The render-side expansion bomb: 62 characters that killed the process
  ([spintax-js#69](https://github.com/investblog/spintax-js/issues/69)).

      #set %a% = %b% %b%
      #set %b% = %a% %a%
      %a%

  Every expansion replaces one reference with two, so the text doubles and the depth cap of
  50 permits 2^50. Measured here BEFORE the budget, on this engine: a plural naming %a% in
  its forms aborted with EOutOfMemory -- an exception escaping SpRender, which spec sec.9.2
  says never happens on content -- and a bare reference, or one inside a permutation, ran
  past 60 s without answering. The cycle guard never fires: an acyclic chain of doubling
  definitions does the same. Live in every engine of the family, and old, not from this
  week.

  What is asserted here is the CONTRACT: every shape answers, and a reference the budget
  refuses is left LITERAL, which is already what an unknown name renders as. The family
  fixed the rule at 1 MB and made the truncated OUTPUT deliberately not parity-gated -- the
  engines expand by different mechanisms and stop in different places -- so each pins its
  own bound in its own suite, which is what the length check below is for. No fixture covers
  any of this; the corpus cannot carry a case that crashes the runner. }
function CountSub(const s, sub: string): Integer;
var p: Integer; rest: string;
begin
  Result := 0;
  rest := s;
  while True do
  begin
    p := Pos(sub, rest);
    if p = 0 then Break;
    Inc(Result);
    rest := Copy(rest, p + Length(sub), MaxInt);
  end;
end;

{ Render with host variables and a first- or last-pick RNG, no post-process. }
function RenderVars(const tmpl: string; const names, values: array of string;
  last: Boolean): string;
var ctx: TSpContext; i: Integer;
begin
  ctx := Default(TSpContext);
  ctx.Locale := 'en'; ctx.PostProcess := False;
  if last then ctx.Rng := TLastRng.Create else ctx.Rng := TFirstRng.Create;
  ctx.Vars := TStrMap.Create;
  try
    for i := 0 to High(names) do ctx.Vars.Add(names[i], values[i]);
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free; ctx.Vars.Free;
  end;
end;

function BombRender(const body, locale: string): string;
var r: string;
begin
  r := RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10 + body, locale);
  if Length(r) <= 4 * 1024 * 1024 then Result := 'bounded' else Result := 'UNBOUNDED';
  if (Pos('%a%', r) > 0) or (Pos('%b%', r) > 0) then Result := Result + ', refs left literal'
  else Result := Result + ', no refs left';
end;

{ A resolver that answers every #include with the bomb, for the one-versus-many check. }
type
  TBombResolver = class(TSpIncludeResolver)
  public
    function Resolve(const Ref: string; out Text: string): Boolean; override;
  end;

function TBombResolver.Resolve(const Ref: string; out Text: string): Boolean;
begin
  Text := '#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'%a%';
  Result := Ref = 'bomb';
end;

function RenderWithIncludes(const tmpl: string): string;
var ctx: TSpContext; res: TBombResolver;
begin
  res := TBombResolver.Create;
  ctx := Default(TSpContext);
  ctx.Locale := 'en'; ctx.PostProcess := False;
  ctx.Rng := TFirstRng.Create; ctx.IncludeResolver := res;
  try Result := SpRender(tmpl, ctx); finally ctx.Rng.Free; res.Free; end;
end;

procedure TestRenderExpansionBudget;
var tpl: TSpTemplate; ctx: TSpContext; first, deep, tail: string; i: Integer;
begin
  { Defining the pair is harmless; so is testing it, because a conditional reads
    truthiness and never expands the value. Both measured on the reference too. }
  Check('bomb/defining-the-pair-is-harmless',
        BombRender('plain text', ''), 'bounded, no refs left');
  Check('bomb/a-conditional-never-expands',
        RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'{?a?yes|no}', ''),
        #10#10'yes');

  { It is not a construct that is unsafe -- it is ANY reference that makes the value
    expand. One from the general variable path, one from inside a permutation. }
  Check('bomb/a-bare-reference-is-bounded',    BombRender('%a%', ''),     'bounded, refs left literal');
  Check('bomb/inside-a-permutation-is-bounded', BombRender('[%a%|z]', ''), 'bounded, refs left literal');

  { Through #def, which is a DIFFERENT path: a definition is rolled once per render, before
    the body is walked, and the roll renders its value. Measured against the previous commit
    -- this shape ran past 90 s there and answers in 159 ms here. }
  Check('bomb/through-a-def-roll-is-bounded',
        BoolToStr(Length(RenderIn('#def %a% = %b% %b%'#10'#def %b% = %a% %a%'#10'%a%', ''))
                  <= 4 * 1024 * 1024, True), 'True');

  { The count slot resolves to text rather than a number, so the block erases -- which is
    what it has always done for a count that did not resolve. No new output shape. }
  Check('bomb/an-unresolved-count-still-erases',
        RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'{plural %a%: one|two}', 'en'),
        #10#10);

  { EVERY substitution is charged, the plain ones included -- the family's rule since
    @spintax/core 0.7.0, and PHP's from the start. Until 2026-09-12 a value carrying no
    construct was free here, on the reasoning that it is substituted and never expanded
    again, and a check named `bomb/a-plain-value-is-not-charged` pinned it: twenty references
    to a plain 100 KB #set gave 2 048 021 characters with nothing left literal. The free leaf
    was the one door left open once a re-read construct (spec sec.5.9) could hand
    ResolveVariable references its own fixpoint had cut off: 2^12 of them, each to a plain
    1 KiB value, expanded for nothing -- 4 MiB out of a 1 MiB allowance, an out-of-memory
    abort at 2^20. Found in the reference's review; the two door checks below are its tests.
    Measured against @spintax/core 0.7.0 on 2026-09-12: the twenty references leave NINE
    literal and 1 126 466 characters (ten charges of 100 KB fit the purse and the eleventh is
    allowed on a purse that is not yet empty); the ten #def hops still give 102 402, for the
    same arithmetic. Both to the byte here. }
  deep := StringOfChar('w', 100 * 1024);
  tail := '';
  for i := 1 to 20 do tail := tail + '%big% ';
  first := RenderIn('#set %big% = ' + deep + #10 + tail, '');
  Check('bomb/a-plain-value-is-charged-too',
        IntToStr(Length(first)) + ' ' + IntToStr(CountSub(first, '%big%')), '1126466 9');
  tail := '#set %v0% = ' + deep + #10;
  for i := 1 to 10 do tail := tail + '#def %v' + IntToStr(i) + '% = %v' + IntToStr(i - 1) + '%'#10;
  Check('bomb/a-plain-value-through-ten-def-hops',
        IntToStr(Length(RenderIn(tail + '%v10%', ''))), '102402');

  { The door itself, on both sides of the bracket: 2^12 references to a 1 KiB plain value,
    reached through a doubling chain. Inside a construct the fixpoint charges the first
    ~1 MiB and leaves the rest literal, and the re-read must not hand those leftovers to a
    free path; at top level the same chain used to be bounded by nothing at all. The bound
    is the reference test's; the byte counts are not gated (1 030 238 and 1 042 451 there). }
  tail := '#set %d0% = %x% %x%'#10;
  for i := 1 to 11 do
    tail := tail + '#set %d' + IntToStr(i) + '% = %d' + IntToStr(i - 1) + '% %d' + IntToStr(i - 1) + '%'#10;
  deep := StringOfChar('a', 1024);
  first := RenderVars(tail + '{%d11%}', ['x'], [deep], False);
  Check('bomb/a-budget-cut-reference-is-not-spliced-for-free',
        BoolToStr((Length(first) < 1024 * 1024 + 64 * 1024) and (Pos('%x%', first) > 0), True),
        'True');
  first := RenderVars(tail + '%d11%', ['x'], [deep], False);
  Check('bomb/a-plain-value-is-not-a-free-leaf-at-top-level-either',
        BoolToStr(Length(first) < 1024 * 1024 + 64 * 1024, True), 'True');

  { This engine's OWN bound, pinned here because the family says the truncated output is
    deliberately not parity-gated and no fixture carries it: the engines expand by different
    mechanisms and stop in different places, so each pins its own. Ours happens to agree
    with the reference to the byte on this shape, which is worth knowing and is not a
    contract -- what IS the contract is that the render terminates, stays lenient, and
    leaves what it could not afford as literal. Half of what it was (1 198 225) before every
    substitution was charged: the one at the depth cap used to be free. Same number for the
    bomb inside braces, here and on the reference. }
  Check('bomb/this-engine-stops-where-it-says-it-does',
        IntToStr(Length(RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'%a%', ''))),
        '599193');
  Check('bomb/inside-braces-stops-at-the-same-place',
        IntToStr(Length(RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'{%a%}', ''))),
        '599193');

  { CONTROL, and the point of the whole design: an ordinary template never meets the
    budget, so nothing that renders today renders differently. }
  Check('bomb/an-ordinary-template-is-untouched',
        RenderIn('#set %x% = hello'#10'#def %y% = world'#10'%x% %y% %x%', ''),
        #10#10'hello world hello');

  { ONE purse for the whole call, #include children and all. A budget created per child
    document bounds each subtree and bounds nothing overall -- upstream measured fifty
    include lines over one 62-character bomb turning 690 bytes into 57 MB. Five includes of
    the same bomb must therefore cost about ONE budget, not five: the first spends it and
    the rest render their references literal. The implementation shares a pointer, and
    nothing else in this file would notice if a child reset it. Codex review, 2026-08-18. }
  deep := RenderWithIncludes('#include "bomb"'#10);
  tail := RenderWithIncludes('#include "bomb"'#10'#include "bomb"'#10'#include "bomb"'#10 +
                             '#include "bomb"'#10'#include "bomb"'#10);
  Check('bomb/includes-share-one-budget',
        BoolToStr((Length(tail) > 0) and (Length(tail) < Length(deep) + 4096), True), 'True');

  { The budget is per RENDER, not per process and not per compiled template -- a counter
    that carried over would make the second render of one template differ from the first,
    which is the worst shape this could have taken: a host renders a compiled template in a
    loop, and only the first one would be right. Both entry points share RenderTop, which
    owns the counter, and this asserts that they do. }
  tpl := SpCompile('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'%a%');
  try
    ctx := Default(TSpContext);
    ctx.Locale := 'en'; ctx.PostProcess := False; ctx.Rng := TFirstRng.Create;
    try
      first := SpRenderCompiled(tpl, ctx);
      Check('bomb/budget-is-per-render-not-cumulative-compiled',
            BoolToStr((SpRenderCompiled(tpl, ctx) = first) and
                      (SpRenderCompiled(tpl, ctx) = first), True), 'True');
    finally ctx.Rng.Free; end;
  finally tpl.Free; end;
  Check('bomb/budget-is-per-render-not-cumulative-sprender',
        BoolToStr(RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'%a%', '') =
                  RenderIn('#set %a% = %b% %b%'#10'#set %b% = %a% %a%'#10'%a%', ''), True),
        'True');
end;

{ A %var% written DIRECTLY inside braces or square brackets is spliced as TEXT before the
  construct is split (spec sec.5.9; engine issue #5, spintax-js#78, mirrored from
  @spintax/core 0.7.0). The corpus carries the rule itself -- nineteen splice/* fixtures --
  so what is here is what no fixture expresses: the untouched class, the hop budget reached
  through a macro, the two consequences a triggered construct inherits from PHP's text, the
  neutralize edge, and the compiled path. Every expectation measured against @spintax/core
  0.7.0 on 2026-09-12; the RNG is first- or last-pick, which the corpus itself uses. }
procedure TestSplice;
var chain, r, exp, x51, y51: string; i: Integer; tpl: TSpTemplate; ctx: TSpContext;
begin
  { The untouched class: a value with no structural character re-reads to the very tree the
    parser built -- same element count, same draws, same order. }
  Check('splice/plain-values-keep-the-tree',
        RenderVars('[%a%|%b%|c]', ['a', 'b'], ['x', 'y'], False), 'y c x');
  Check('splice/plain-values-keep-the-tree-in-braces',
        RenderVars('{%a%|%b%}', ['a', 'b'], ['x', 'y'], True), 'y');

  { The hop budget is 51 inside a bracket exactly as outside one -- the corpus knot pin,
    moved inside braces -- and whatever the fixpoint leaves is frozen. }
  x51 := StringOfChar('x', 51); y51 := StringOfChar('y', 51);
  Check('splice/knot-in-braces', RenderFirst('#set %b% = x%b%y'#10'{%b%}'), #10 + x51 + '%b%' + y51);
  Check('splice/mutual-cycle-in-braces', RenderFirst('#set %a% = %b%'#10'#set %b% = %a%'#10'{%a%}'), #10#10'%b%');
  { Reached through a macro re-parse the construct has already spent one hop: the fixpoint
    gets 50 passes -- the 51st hop overall -- and a flat 51 would leave %a52% here. }
  chain := '';
  for i := 1 to 59 do chain := chain + '#set %a' + IntToStr(i) + '% = %a' + IntToStr(i + 1) + '%'#10;
  Check('splice/through-a-macro-the-hop-is-already-spent',
        RenderFirst('#set %v% = {%a1%|x}'#10 + chain + '#set %a60% = END'#10'%v%'), #10#10'%a51%');
  { One deeper than the corpus's 51st-hop split: the reference is what is left, frozen, not
    spliced a 52nd time. }
  chain := '';
  for i := 1 to 51 do chain := chain + '#set %a' + IntToStr(i) + '% = %a' + IntToStr(i + 1) + '%'#10;
  Check('splice/52-deep-chain-stays-literal',
        RenderVars(chain + '#set %a52% = x|y'#10'{%a1%}', [], [], True), #10#10'%a52%');
  { A frozen leftover inside a nested construct stays frozen there too (last-pick: no swap). }
  Check('splice/frozen-leftover-in-a-nested-construct',
        RenderVars('#set %b% = x%b%y'#10'[{%b%}|z]', [], [], True), #10 + x51 + '%b%' + y51 + ' z');

  { Two consequences a re-read construct inherits from PHP, both new to a tree walk: a
    conditional's taken branch is trimmed at the element's edge, and an element that became
    empty is dropped before the shuffle.

    The third was the CONTROL until 2026-09-16 and pinned the opposite answer: a conditional
    with no reference in it did not mark the construct, so the empty element survived and
    printed its separator. spintax-js#80 makes a conditional mark ON SIGHT -- the plugin
    resolves it before any bracket is read, so an empty branch leaves an empty element
    whatever the branch holds -- and the reference renders `a c` here too (re-measured
    2026-09-16 through its own pipeline with the `last` strategy). An element that renders
    empty is dropped by the same rule now, re-read or not, so the two paths agree. }
  Check('splice/taken-branch-trimmed-at-the-edge',
        RenderVars('#set %f% = 1'#10'[{?f? %L% |y}|c]', ['L'], ['x'], True), #10'x c');
  Check('splice/empty-element-dropped',
        RenderVars('#set %f% = 1'#10'[a|{?f?%E%|x}|c]', ['E'], [''], True), #10'a c');
  Check('splice/conditional-marks-with-no-reference-in-it',
        RenderVars('#set %f% = 1'#10'[a|{?f?|x}|c]', [], [], True), #10'a c');

  { A config that is an HTML start tag is CONTENT, so the header holds nothing -- and the
    reference in it still marks the construct, as part of the first element's text. The two
    paths to a mark, header and option, agree here. }
  Check('splice/html-tag-config-reference-still-marks',
        RenderVars('[<li class="%s%">a|b]', ['S'], [', '], True), 'ali class=", "b');
  { A trailing `<...>` on the LAST part is not a per-element separator (there is no element
    after it), so a conditional written there is ordinary option text -- and marks as one. }
  Check('splice/conditional-in-a-last-part-separator-is-text',
        RenderVars('[a|b<{?f?,|;}>]', ['f'], ['1'], True), 'a b<,>');

  { A reference the expansion does not substitute is copied WHOLE, so its closing `%` cannot
    open the next one. The reference is a global `%(\w+)%` replace and its matches do not
    overlap; this port's fixpoint advanced one character there, so with `b` defined
    `%nope%b%nope%` came out `%nopeanope%` -- the overlapping `%b%` substituted, a name the
    author never wrote. Reachable only on the re-read path, where this text is scanned rather
    than parsed, which is why the tree path renders it correctly and no fixture caught it.
    Found by review, 2026-09-16; as old as the fixpoint. Measured against the reference. }
  Check('splice/unsubstituted-reference-is-copied-whole',
        RenderVars('{%nope%b%nope%|c}', ['b'], ['a'], False), '%nope%b%nope%');
  Check('splice/unsubstituted-reference-in-a-permutation',
        RenderVars('[%nope%b%nope%|c]', ['b'], ['a'], False), 'c %nope%b%nope%');

  { The single-separator config form is text to the reference too. }
  Check('splice/single-separator-form-from-a-variable',
        RenderVars('[<%S%>a|b]', ['S'], ['+'], True), 'a+b');

  { A construct nested inside another one still gets its own re-read. Since 2026-09-16 it does
    NOT get its own retained body when an ancestor kept one: the ancestor's body contains it,
    so either the ancestor's splice fires and re-parses this subtree out of the spliced text,
    or nothing the same passes could do to this body could have changed the ancestor's either.
    That is what keeps retention one body per marked CHAIN instead of one per marked LEVEL.

    The first three have an UNMARKED ancestor, which must suppress nothing; the rest have a
    marked one, including the case the soundness argument turns on -- an outer mark that is a
    name nothing defines, whose own re-read therefore changes only what the inner one would
    have changed anyway.

    Both directions are mutant-confirmed rather than argued. Marking descendants WITHOUT the
    ancestor keeping anything fails exactly the first three (and moves 1 504 and 1 559 of
    50 072 generated templates, so the differential sees it too); letting the re-read's own
    parse INHERIT the flag, so a construct re-parsed out of a spliced body never splices again,
    fails all six and fifteen older splice checks with them. Expectations measured against
    @spintax/core through its own pipeline. }
  Check('splice/nested-mark-under-an-unmarked-ancestor',
        RenderVars('{{%L%z}}', ['L'], ['x|y'], False), 'x');
  Check('splice/nested-mark-under-an-unmarked-ancestor-last',
        RenderVars('{{%L%z}}', ['L'], ['x|y'], True), 'yz');
  Check('splice/nested-mark-in-a-permutation-chain',
        RenderVars('[[%L%z]]', ['L'], ['x|y'], False), 'yz x');
  Check('splice/mark-inside-a-marked-ancestor',
        RenderVars('{%L%{%L%z}}', ['L'], ['x|y'], True), 'yyz');
  Check('splice/marked-ancestor-whose-own-reference-is-undefined',
        RenderVars('{%nope%{%L%z}}', ['L'], ['x|y'], False), '%nope%x');
  Check('splice/conditional-ancestor-with-a-reference-below-it',
        RenderVars('{{?f?q}{%L%z}}', ['L', 'f'], ['x|y', '1'], False), 'qx');

  { A separator is TEXT, so a bracket inside it is a character and not nesting. These are the
    shapes that broke every attempt to spot separators in the RAW text before retaining a
    body -- skipping the bracket pair hid the reference, the body was never retained, and the
    separator reached the output as a literal `%S%`. The parser now reads the PARSED separator
    fields, as the authority does, so the group below pins behaviour that no longer depends on
    guessing. Measured against @spintax/core 0.7.0, 2026-09-12; last-pick (no swap) pins each. }
  Check('splice/reference-in-a-separator-holding-brackets',
        RenderVars('[<sep="[%S%]">a|b]', ['S'], [', '], True), 'a[, ]b');
  Check('splice/reference-in-a-separator-holding-braces',
        RenderVars('[<sep="{%S%}">a|b]', ['S'], [', '], True), 'a{, }b');
  Check('splice/reference-in-a-per-element-separator-holding-brackets',
        RenderVars('[a <[%S%]> | b]', ['S'], [', '], True), 'a[, ]b');

  { The two separator grammars DISAGREE about a quote: a config stops at the first `>` outside
    quotes (ParsePermConfig), a per-element separator treats the quote as ordinary text and
    stops at the first `>` at all (extractTrailingSep, and the reference's own version). A
    raw-text guess at the separator had to satisfy both and got one wrong; reading the parsed
    fields satisfies both by construction. Measured against @spintax/core 0.7.0, 2026-09-12:
    the quote is part of the separator and survives into the output. }
  Check('splice/per-element-separator-with-an-unmatched-quote',
        RenderVars('[a <"[%S%]> | b]', ['S'], [', '], True), 'a"[, ]b');
  Check('splice/per-element-separator-with-a-quote-and-no-brackets',
        RenderVars('[a <"%S%> | b]', ['S'], [', '], True), 'a", b');
  { ...and the config's rule still holds where IT applies: a quoted `>` is separator text. }
  Check('splice/config-separator-holding-a-quoted-angle-bracket',
        RenderVars('[<sep="a>b">x|y]', [], [], True), 'xa>by');
  { The complement of the check above, which carries no reference and so cannot tell a right
    answer from a lucky one: here the reference sits AFTER the quoted `>`, behind brackets,
    where a reader following the per-element grammar would stop early and skip `[%S%]` as a
    nested construct. }
  Check('splice/config-separator-with-the-reference-past-a-quoted-angle-bracket',
        RenderVars('[<sep="a>[%S%]">x|y]', ['S'], [', '], True), 'xa>[, ]y');

  { SplitTopLevel counts depth with a SIGN, so `][` in an option is a stray close then a stray
    open, the `|` after it is a real cut, and that `[` is a literal in the part the parser
    reads -- which makes %L% a direct reference. A retention check run over the joined body
    paired the `[` with the `]` in the next option and stepped over the reference, and the
    value rendered unsplit. Measured against @spintax/core 0.7.0, 2026-09-12: the outcome set
    is `]`, `][x` and `y`, so first-pick shows the split. }
  Check('splice/signed-depth-stray-brackets-still-split',
        RenderVars('{][%L%|]}', ['L'], ['x|y'], False), '][x');

  { An ENUMERATION has no config and no per-element separators, so an angle region in its
    body is ordinary text: a reference inside brackets there belongs to the permutation the
    brackets make, and it is that construct which splices. Both measured against
    @spintax/core 0.7.0, 2026-09-12 -- note the inner one trims to a bare comma. }
  Check('splice/angle-text-in-an-enumeration-is-just-text',
        RenderVars('{a<%S%>b|c}', ['S'], [', '], False), 'a<, >b');
  Check('splice/angle-wrapped-brackets-in-an-enumeration-belong-to-the-inner-construct',
        RenderVars('{a<[%S%]>b|c}', ['S'], [', '], False), 'a<,>b');

  { A reference buried TWO conditionals deep still belongs to the construct around them, and
    that is the shape the retention prefilter is most likely to get wrong if anyone
    "simplifies" it: MayHoldDirectReference must ENTER a conditional and step over anything
    else, so a scan that skipped every nested brace would drop Raw here and silently render
    the pre-splice answer. Measured against @spintax/core 0.7.0, 2026-09-12: the outer
    enumeration offers x, p and q, and the permutation shuffles c with the two spliced
    elements. Last-pick RNG, so no swap. }
  Check('splice/reference-two-conditionals-deep-still-splits',
        RenderVars('{x|{?f?{?g?%L%|a}|b}}', ['L', 'f', 'g'], ['p|q', '1', '1'], True), 'q');
  Check('splice/reference-two-conditionals-deep-in-a-permutation',
        RenderVars('[c|{?f?{?g?%L%|a}|b}]', ['L', 'f', 'g'], ['p|q', '1', '1'], True),
        'c p q');
  { A top-level conditional is not a construct that splits: its branch is finished text. }
  Check('splice/top-level-conditional-does-not-split',
        RenderVars('{?L?%L%|none}', ['L'], ['x|y'], True), 'x|y');
  { An undefined name and a list side by side: one literal element, two spliced ones. }
  Check('splice/undefined-beside-a-list',
        RenderVars('[%nope%|%L%]', ['L'], ['x|y'], True), '%nope% x y');

  { neutralize() shields a value's brackets, not its pipe: inside the author's own construct
    a neutralized list still splits, in every engine -- this one was immune only by the
    defect. Shielding the pipe would be a family-wide contract change. }
  Check('splice/neutralized-value-still-splits-on-its-pipe',
        RenderVars('[<sep=", ">%v%]', ['v'], [SpNeutralize('[a|b]')], True), '[a, b]');
  Check('splice/neutralized-value-still-splits-on-its-pipe-first',
        RenderVars('[<sep=", ">%v%]', ['v'], [SpNeutralize('[a|b]')], False), 'b], [a');

  { Deep nesting with a reference in every level answers instead of overflowing. Every walk
    over the tree is iterative now -- the direct-reference scan, the re-read, ParseSequence
    (spec sec.5.11), and since 2026-09-16 the render walk and the tree's destructor too. What
    stops first is the heap, and at depths far past anything a suite should run: 5 000 is here
    to defend the ROUTE, and the ceilings are measured in the spec rather than gated. }
  r := '';
  for i := 1 to 5000 do r := r + '{%x%|';
  r := r + 'z';
  for i := 1 to 5000 do r := r + '}';
  Check('splice/deep-nesting-answers', RenderVars(r, ['x'], ['a'], False), 'a');

  { A deeply nested RUNTIME VALUE in a branch the RNG does not pick. Before the splice this
    cost nothing -- an unpicked option was never walked, so the value was never parsed. The
    re-read expands the body BEFORE the pick, exactly as the reference does, so the value
    reaches ParseSequence whichever option wins. That widened the reach of what was then a
    recursive parser, which is why sec.5.11 rewrote it in the same release.

    The floor here is 5 000 for COST, not for confidence: a 20 000-level render takes 7.6 s
    and this suite runs twice on every push. The depths that actually separate the walks are
    measured in spec sec.5.9, sec.5.11 and sec.5.14 rather than gated, the same way sec.5.6
    keeps its nesting-cost numbers out of the suite. What this check defends is the route: a
    regression that made the unpicked branch raise again would fail here.

    It is also the one shape that exercises the DESTRUCTOR on its own -- the tree is built by
    the re-read and freed without ever being rendered. }
  r := '';
  for i := 1 to 5000 do r := r + '{q|';
  r := r + 'z';
  for i := 1 to 5000 do r := r + '}';
  Check('splice/deep-value-in-an-unpicked-branch-answers',
        RenderVars('{ok|%deep%}', ['deep'], [r], False), 'ok');

  { Two more route shapes. A permutation nests through its ELEMENTS, which is the path whose
    pending carries every option rather than one, and whose two draws must wait for the last of
    them -- that one cost Pascal frames per level before 2026-09-16.

    The spliced chain is here for a different reason, and the reason it is NOT here is worth
    recording: a chain of constructs each carrying a reference in its separator does not stack
    re-reads, because the fixpoint runs over the whole body and the first splice resolves every
    separator below it at once (the recursive walk answered 50 000 of these). What it does
    exercise is a marked construct rendering a re-parsed body at depth, on the walk's own stack.

    The expectations are derived rather than typed, and the derivation was confirmed against
    @spintax/core at depths 1..4 through its own pipeline: a two-element permutation makes no
    size draw (min = max) and its one shuffle step swaps under a first-pick RNG, so every level
    puts its `q` in front -- and in the spliced chain each level's own separator appears, which
    is what keeps this check from passing vacuously if the re-read stopped firing. The
    separator is QUOTED on purpose: unquoted, `sep=%s1%` parses to the default and the splice
    would leave no trace in the output (spec sec.5.13). }
  r := '';
  for i := 1 to 5000 do r := r + '[';
  r := r + 'z';
  for i := 1 to 5000 do r := r + '|q]';
  exp := '';
  for i := 1 to 5000 do exp := exp + 'q ';
  Check('render/deep-permutation-chain-answers', RenderVars(r, [], [], False), exp + 'z');

  r := '';
  for i := 1 to 2000 do
    if Odd(i) then r := r + '[<sep="%S1%">' else r := r + '[<sep="%S2%">';
  r := r + 'z';
  for i := 1 to 2000 do r := r + '|q]';
  { The loop above writes the OUTERMOST level first, so the separators come out in the order
    they were written -- level 1's, then level 2's, down to the innermost. }
  exp := '';
  for i := 1 to 2000 do
    if Odd(i) then exp := exp + 'q - ' else exp := exp + 'q + ';
  Check('render/deep-splice-chain-answers',
        RenderVars(r, ['S1', 'S2'], [' - ', ' + '], False), exp + 'z');

  { The compiled path keeps the raw body across the compile, so a compiled template splices
    exactly as SpRender does. }
  tpl := SpCompile('[<minsize=2;maxsize=2;sep=", ">%L%]');
  try
    ctx := Default(TSpContext);
    ctx.Locale := 'en'; ctx.PostProcess := False; ctx.Rng := TFirstRng.Create;
    ctx.Vars := TStrMap.Create; ctx.Vars.Add('L', 'a|b|c');
    try
      Check('splice/compiled-template-splices-too', SpRenderCompiled(tpl, ctx), 'b, c');
    finally ctx.Rng.Free; ctx.Vars.Free; end;
  finally tpl.Free; end;
end;

{ Render over an injected sequence of raw RNG values, the way the corpus's own
  sequence-strategy cases do -- the only instrument that can see a draw being SPENT. An
  outcome-set check cannot: a construct that consumes a draw it should not still reaches
  every one of its options, just under different seeds. }
function SeqRender(const tmpl: string; const seq: array of Integer): string;
var ctx: TSpContext;
begin
  ctx := Default(TSpContext);
  ctx.Locale := 'en'; ctx.PostProcess := False;
  ctx.Rng := TSequenceRng.Create(seq);
  try Result := SpRender(tmpl, ctx); finally ctx.Rng.Free; end;
end;

{ A construct with ONE option is not a choice, and must not cost a draw.

  The reference's randomInt returns min when min = max without touching the generator,
  mirroring the plugin's random_int, and this engine already short-circuits both of the
  permutation's draws. RenderEnumeration was the one site that did not, so every
  one-option spin silently advanced the stream and shifted every later choice in the
  document. Ordinary content reaches it -- a spin with no pipe is a one-option spin, and a
  lone braced placeholder in prose is the shape the GSA guide itself uses.

  Found by a Codex review of the splice work, because the GSA escape for a block opening
  with a question mark puts an empty enumeration in front of every such block; the
  divergence is older than the splice. Cross-engine RNG parity is a non-goal, so this is
  pinned here rather than in the corpus, which has no fixture that pairs a one-option
  construct with a later choice. Measured against @spintax/core 0.7.0, 2026-09-12. }
procedure TestSingleOptionDraw;
begin
  { control: two real choices consume one draw each, so the second spin sees seq[1] }
  Check('draw/two-real-choices-consume-two', SeqRender('{a|b} {x|y}', [0, 1]), 'a y');
  { and the one-option forms consume nothing, so the second spin still sees seq[0] }
  Check('draw/one-option-enumeration-costs-nothing', SeqRender('{solo} {x|y}', [0, 1]), 'solo x');
  Check('draw/empty-enumeration-costs-nothing', SeqRender('{} {x|y}', [0, 1]), ' x');
  Check('draw/empty-permutation-costs-nothing', SeqRender('[] {x|y}', [0, 1]), ' x');
  { the GSA escape, at engine level: the block still spins over the author's text AND
    leaves the stream where it found it }
  Check('draw/gsa-escape-shape-spins', SeqRender('{{}?a?b|c} {x|y}', [0, 0, 1]), '?a?b x');
  Check('draw/gsa-escape-shape-second-option', SeqRender('{{}?a?b|c} {x|y}', [1, 0, 1]), 'c x');

  { A permutation element that renders empty is dropped BEFORE the shuffle (spintax-js#80),
    so it does not spend the draw it would have. The same instrument as above, for the same
    reason: an outcome-set check cannot see a draw that was not taken. The pair runs ONE
    sequence over one shape and differs only in whether the nested spin picks its empty
    option. Measured against the reference's own pipeline, 2026-09-16. }
  Check('draw/dropped-element-spends-fewer-draws', SeqRender('[a|{x|}|b|c]', [1, 1, 0, 0]), 'c a b');
  Check('draw/nothing-dropped-spends-them-all', SeqRender('[a|{x|w}|b|c]', [1, 1, 0, 0]), 'c b a w');
  { ...and the size pick counts what REMAINS: two elements here, so a maxsize of 3 cannot ask
    for three. The corpus pins the equal-bounds form; this pins a range. }
  Check('draw/dropped-element-narrows-a-range',
        SeqRender('[<minsize=1;maxsize=3>a|{x|}|b]', [2, 0, 1]), 'a');
end;

{ Conditional truthiness over the FULL whitespace class.

  Conditional truthiness is parity-REQUIRED (spec sec.3), and every other engine decides it
  with `/\S/u`. This port tested six ASCII characters byte by byte, so a variable holding
  one Unicode space rendered the OTHER branch. No corpus fixture carries a Unicode space,
  and none of the 500 checks beside this one did either; found by Codex review of the
  count-slot work, which had just given the predicate a second caller.

  Every line below is the reference's own answer, measured 2026-08-18 case for case and
  re-measured 2026-09-16, when the family moved the class from JavaScript's `\s` to PCRE2's
  UCP one (`@spintax/core` 0.8.0). The controls at the end keep the class from being widened
  into "anything non-ASCII". }
procedure TestConditionalTruthiness;
  function Cp(c: LongWord): string;
  begin
    Result := SpCodePointToStr(c);
  end;
  function Branch(const value: string): string;
  begin
    Result := RenderIn('#set %flag% = ' + value + #10'{?flag?THEN|ELSE}', '');
  end;
begin
  Check('truthy/plain-text',      Branch('x'),        #10'THEN');
  Check('truthy/ascii-space',     Branch(' '),        #10'ELSE');
  Check('truthy/tab',             Branch(#9),         #10'ELSE');
  Check('truthy/vertical-tab',    Branch(#11),        #10'ELSE');
  Check('truthy/form-feed',       Branch(#12),        #10'ELSE');
  { The half this port had wrong: all of these are whitespace to `/\S/u`. }
  Check('truthy/nbsp',            Branch(Cp($00A0)),  #10'ELSE');
  Check('truthy/ogham-space',     Branch(Cp($1680)),  #10'ELSE');
  Check('truthy/en-quad',         Branch(Cp($2000)),  #10'ELSE');
  Check('truthy/hair-space',      Branch(Cp($200A)),  #10'ELSE');
  { U+2028 and U+2029 are in the class but never reach a #set VALUE: they end the directive
    line in both engines, so the value is empty and the separator survives as text. Pinned
    because the first measurement of them here was taken through a trim() that ate the
    separator, and the wrong expectation went into this file before the suite rejected it.
    The trailing `x` is what tells the two readings apart -- if the value ran to the end of
    the line it would hold an 'x' and the branch would be THEN. }
  Check('truthy/line-separator',  Branch(Cp($2028)),  Cp($2028) + #10'ELSE');
  Check('truthy/para-separator',  Branch(Cp($2029)),  Cp($2029) + #10'ELSE');
  Check('truthy/line-separator-ends-the-value',
        Branch(Cp($2028) + 'x'), Cp($2028) + 'x'#10'ELSE');
  Check('truthy/narrow-nbsp',     Branch(Cp($202F)),  #10'ELSE');
  Check('truthy/medium-math',     Branch(Cp($205F)),  #10'ELSE');
  Check('truthy/ideographic',     Branch(Cp($3000)),  #10'ELSE');
  { The three code points where PCRE2's UCP class and JavaScript's disagree. The class is
    PCRE2's (`/\S/u` in the plugin), and until 2026-09-16 this file pinned JavaScript's
    answer for all three -- measured then against a reference that had the same defect, which
    is how a "measured" expectation can still be the wrong one. Re-measured against
    `@spintax/core` main, 2026-09-16, through a #set value and through the context alike. }
  Check('truthy/next-line',       Branch(Cp($0085)),  #10'ELSE');
  Check('truthy/mongolian-vs',    Branch(Cp($180E)),  #10'ELSE');
  Check('truthy/bom',             Branch(Cp($FEFF)),  #10'THEN');
  { Negative controls: NOT whitespace, so the variable is truthy. A class widened to
    "non-ASCII" would fail both, and so does the BOM above. }
  Check('truthy/zero-width-space', Branch(Cp($200B)), #10'THEN');
  Check('truthy/hangul-filler',    Branch(Cp($3164)), #10'THEN');
  { A space among real text is still text, and inversion still inverts. }
  Check('truthy/space-then-text',  Branch(Cp($00A0) + 'x'), #10'THEN');
  Check('truthy/inverted-nbsp',
        RenderIn('#set %flag% = ' + Cp($00A0) + #10'{?!flag?THEN|ELSE}', ''), #10'THEN');
  { And the count slot decides the same way, which is the caller that found this. }
  Check('truthy/count-slot-nbsp',
        RenderIn('#set %flag% = ' + Cp($00A0) + #10'#set %n% = {?flag?1|2}'#10 +
                 '{plural %n%: one|two}', 'en'), #10#10'two');
end;

{ Counting the form list the way the RENDERER will split it (spintax-js#66), and resolving
  a conditional in the COUNT slot (spintax-js#67). The corpus carries 12 + 8 fixtures for
  the two, all passing; what follows is only what no fixture can say.

  Three things it cannot: the corpus schema has no knownVariables field, so the rule that a
  host-declared name outranks a definition of the same name is gated nowhere else; nothing
  in the schema distinguishes which of two definitions of one name survives; and no fixture
  builds an input big enough to tell an iterative pass from a recursive one.

  Measured on 2026-08-18, this engine, each line built and run before it was written down. }
procedure TestPluralFormCounting;
var deep, tail: string; i: Integer; tpl: TSpTemplate; ctx: TSpContext;
begin
  { The count is taken on the value the host may REPLACE, so a declared name makes it
    unknowable however the template defines it. The line below it is the control: without
    the declaration the very same template is judged, and judged invalid. }
  Check('formcount/host-name-outranks-a-def',
        Diags('#def %x% = a|b'#10'{plural 1: one|%x%}', ['x']), '');
  Check('formcount/same-template-without-the-host-name',
        Diags('#def %x% = a|b'#10'{plural 1: one|%x%}', []), 'plural.arity/error');

  { Two definitions of one name: the LAST value is the one every reader sees, because the
    reference's extractDirectives returns maps. Here that is the difference between a
    verdict and none -- `one|a|b|c` is four forms where ru wants three, while the first
    value alone would have been exactly right. This port used to walk every occurrence and
    resolve to the FIRST, which invented diagnostics the family does not give and lost
    others it does. }
  Check('formcount/last-definition-is-the-one-counted',
        DiagsIn('#def %f% = a|b'#10'#def %f% = a|b|c'#10'{plural 1: one|%f%}', 'ru'),
        'invalid: definition.duplicate-name/error plural.arity/error');
  Check('formcount/first-definition-alone-would-be-valid',
        DiagsIn('#def %f% = a|b'#10'{plural 1: one|%f%}', 'ru'), 'valid: ');

  { A cycle in the form list exhausts the expansion budget, and the budget is a retreat:
    no count, therefore no count-based verdict. The circular-reference errors are the
    validator's own, reported by the definition graph and unrelated to the plural. }
  Check('formcount/a-cycle-files-no-plural-verdict',
        DiagsIn('#set %a% = %b%'#10'#set %b% = %a%'#10'{plural 1: one|%a%}', 'en'),
        'invalid: variable.circular-reference/error variable.circular-reference/error');

  { The count slot resolves conditionals before the numeric test. A `{?` that is NOT a
    conditional is left exactly as written -- to the parser it is an enumeration, and
    enumerations resolve after plurals -- so the block is still erased. }
  Check('formcount/malformed-conditional-still-erases',
        RenderIn('#set %n% = {?1|2}'#10'{plural %n%: one|two}', 'en'), #10);

  { The same resolution on the compiled path: SpCompile parses once and SpRenderCompiled
    walks the same plural node, so this cannot diverge -- which is worth one assertion,
    because it is the path a host renders in a loop. }
  tpl := SpCompile('#set %flag% ='#10'#set %n% = {?flag?1|2}'#10'{plural %n%: one|two}');
  try
    ctx := Default(TSpContext);
    ctx.Locale := 'en'; ctx.PostProcess := False; ctx.Rng := TFirstRng.Create;
    try
      Check('formcount/compiled-resolves-the-count-slot', SpRenderCompiled(tpl, ctx),
            #10#10'two');
    finally ctx.Rng.Free; end;
  finally tpl.Free; end;

  { 20 000 nested conditionals in one count slot, and it must not recurse: the reference
    measured a RangeError at ~9000 levels before its pass was made iterative, and SpRender
    must not fail on content. 6 ms here.

    The SECOND of these is the control, and it is why the pair exists. With the flag empty
    the else branch is three characters and the nested chain is never walked -- so the
    first line alone measures the cheap half and says nothing about the other. Truthy, the
    same shape is QUADRATIC (2000 levels 54 ms, 4000 210 ms, 8000 913 ms), because the
    separator scan re-reads the body at every level. The reference is quadratic too and
    slower (393 / 1426 / 4510 ms), and upstream calls bounding such input a host job, so
    this is pinned as behaviour and recorded in spec sec.5.6 as a cost -- not fixed here.
    Found by Codex review, 2026-08-18; 2000 levels keeps the suite fast. }
  deep := ''; tail := '';
  for i := 1 to 20000 do begin deep := deep + '{?flag?'; tail := tail + '|9}'; end;
  Check('formcount/deep-nesting-resolves-without-recursing',
        RenderIn('#set %flag% ='#10'#set %n% = ' + deep + '2' + tail + #10 +
                 '{plural %n%: one|two}', 'en'), #10#10'two');
  deep := ''; tail := '';
  for i := 1 to 2000 do begin deep := deep + '{?flag?'; tail := tail + '|9}'; end;
  Check('formcount/deep-nesting-taken-branch-also-resolves',
        RenderIn('#set %flag% = y'#10'#set %n% = ' + deep + '2' + tail + #10 +
                 '{plural %n%: one|two}', 'en'), #10#10'two');

  { The expansion budget decides a VERDICT, so both halves of how it is measured matter, and
    each of these three lines is a shape that got one of them wrong.

    It bounds GROWTH, not total length: a form list of 65 KB of ordinary text is plainly two
    forms and earns plural.arity under ru. A total-length ceiling called it unknowable and
    returned valid -- ported here from upstream's work in progress, and corrected when
    upstream's own review caught it. No corpus fixture has it. }
  deep := StringOfChar('a', 65 * 1024);
  Check('formcount/a-long-plain-form-list-is-still-counted',
        DiagsIn('{plural 2: one|' + deep + '}', 'ru'), 'invalid: plural.arity/error');

  { And it is counted in UTF-16 code units, the way the reference counts. 40 000 Cyrillic
    code points are 80 KB of UTF-8 and 40 000 units: inside the reference's budget, outside
    a byte-counted one. Measured against @spintax/core, 2026-08-18 -- it reports
    plural.arity here, and a byte count made this port silent. The only assertion in this
    file that can tell the two units apart. }
  deep := SpCodePointToStr($0430);
  while Length(deep) < 80000 do deep := deep + deep;
  deep := Copy(deep, 1, 80000);
  Check('formcount/ceiling-counts-units-not-bytes',
        DiagsIn('#def %x% = ' + deep + #10'{plural 1: %x%}', 'en'),
        'invalid: plural.arity/error');

  { One pass can explode before anything is measured: %a% holding 20 000 refs to %b%, and
    %b% holding 5 000 refs to %c%, is 60 KB after pass 1 -- within budget, so the walk
    continues -- and pass 2 asks for 20 000 x 5 000 references, 300 MB, out of a 75 KB
    template. Acyclic, so nothing else catches it; the corpus's two explosion cases both
    double per pass and are stopped by measuring after the pass. 3.5 s here before the
    budget was enforced DURING the pass, and on a 32-bit build the next size up is an
    out-of-memory crash. Codex review, 2026-08-18. }
  deep := '%b%';
  while Length(deep) < 60000 do deep := deep + deep;
  deep := Copy(deep, 1, 60000);
  tail := '%c%';
  while Length(tail) < 15000 do tail := tail + tail;
  tail := Copy(tail, 1, 15000);
  Check('formcount/one-pass-explosion-is-bounded',
        DiagsIn('#set %a% = ' + deep + #10'#set %b% = ' + tail + #10'#set %c% = z'#10 +
                '{plural 2: one|%a%}', 'en'), 'valid: ');

  { A 9000-link acyclic #set chain named from a form list -- a 205 KB template, and the
    exact size at which the reference's own walk threw RangeError before it was made
    iterative (the Python port died at ~1000). This port's walk was built iterative, and the
    chain outruns the 51-pass budget, so the answer is silence rather than a crash: 289 ms,
    no diagnostic. The corpus has the two explosion cases; nothing in it has a chain this
    long, and a recursive walk would pass every one of those and die here. }
  deep := '';
  for i := 1 to 9000 do deep := deep + '#set %v' + IntToStr(i) + '% = %v' + IntToStr(i + 1) + '%'#10;
  Check('formcount/long-chain-answers-instead-of-overflowing',
        DiagsIn(deep + '#set %v9001% = t'#10'{plural 2: one|%v1%}', 'en'), 'valid: ');

  { An UNBALANCED count slot is legal input: only the whole plural block has to balance,
    and the slot is cut at the first ':'. Matching every brace in one pass is what keeps
    that cheap -- searching for the matching close per '{?' rescans to the end of the
    string each time it fails, which the reference measured at 3 seconds on 78 KB. 40 000
    unmatched openers cost 1 ms here; the slot is not numeric, so the block is erased. }
  Check('formcount/unbalanced-count-slot-is-cheap-and-erases',
        RenderIn('#set %flag% ='#10'#set %n% = ' + StringOfChar('{', 40000) +
                 '{?flag?1|2}'#10'{plural %n%: one|two}', 'en'), #10#10);
end;

function DiagPos(const tmpl, locale, code: string; const knownInc: array of string): string;
var d: TSpDiagList; i: Integer; ki: TStringList;
begin
  ki := nil;
  if Length(knownInc) > 0 then
  begin
    ki := TStringList.Create;
    for i := 0 to High(knownInc) do ki.Add(knownInc[i]);
  end;
  try
    Result := 'not-found';
    d := SpValidate(tmpl, locale, ki, nil);
    try
      for i := 0 to d.Count - 1 do
        if d[i].Code = code then
        begin
          Result := Format('%s @%d:%d..%d:%d',
            [d[i].Severity, d[i].Line, d[i].Column, d[i].EndLine, d[i].EndColumn]);
          Break;
        end;
    finally d.Free; end;
  finally ki.Free; end;
end;

procedure TestDiagPositions;
begin
  { The editor-critical diagnostics get a 1-based line/column and a span. These are the
    exact positions the brief asks Studio to rely on for squiggles and jump-to-error. }
  Check('pos/unexpected-closing',   DiagPos(']', 'en', 'bracket.unexpected-closing', []),
        'error @1:1..1:2');
  Check('pos/unclosed-line-2',      DiagPos('ok'#10'{a|b', 'en', 'bracket.unclosed', []),
        'error @2:1..2:2');
  Check('pos/set-malformed',        DiagPos('#set broken', 'en', 'set.malformed', []),
        'error @1:1..1:5');
  Check('pos/duplicate-later-line', DiagPos('#set %a% = 1'#10'#set %a% = 2', 'en',
        'definition.duplicate-name', []), 'error @2:1..2:5');
  Check('pos/undefined-var-token',  DiagPos('hi %missing%', 'en', 'variable.undefined', []),
        'warning @1:4..1:13');
  Check('pos/include-slug',         DiagPos('#include "missing"', 'en',
        'include.unknown-target', ['other']), 'error @1:11..1:18');
  Check('pos/plural-arity-block',   DiagPos('{plural %n%: a|b|c}', 'en', 'plural.arity', []),
        'error @1:1..1:9');
  { A byte column would land mid-character on non-ASCII; a code-point column does not.
    Cyrillic "нет " is 4 code points, so %x% opens at column 5 whatever the byte width. }
  Check('pos/undefined-after-cyrillic',
        DiagPos('нет %x%', 'en', 'variable.undefined', []), 'warning @1:5..1:8');

  { Comments are stripped before validation, dropping characters AND the newlines inside
    them. Coordinates must still be the SOURCE's, not the stripped text's -- so a diagnostic
    after a block comment lands where an editor sees it, not shifted up/left. }
  { multiline comment before the ref: the block is 2 source lines, so %missing% is line 3 }
  Check('pos/undefined-after-multiline-comment',
        DiagPos('/# comment'#10'   block #/'#10'%missing%', 'en', 'variable.undefined', []),
        'warning @3:1..3:10');
  { inline comment before the diagnostic: the column is the source column, not the stripped one }
  Check('pos/bracket-after-inline-comment',
        DiagPos('x /# c #/]', 'en', 'bracket.unexpected-closing', []), 'error @1:10..1:11');
  { a construct INSIDE a comment yields no diagnostic at all (it was stripped) }
  Check('pos/no-var-diag-inside-comment',
        DiagPos('/# %missing% #/ok', 'en', 'variable.undefined', []), 'not-found');
  Check('pos/no-bracket-diag-inside-comment',
        DiagPos('/# ] #/ok', 'en', 'bracket.unexpected-closing', []), 'not-found');
  { comment IMMEDIATELY AFTER the token: the span's exclusive end must land just past the
    token, not on the next surviving char beyond the comment -- else the squiggle swallows
    the comment. The end-offset is mapped differently from the start for exactly this. }
  Check('pos/span-not-stretched-by-trailing-comment',
        DiagPos('%x%/# c #/ ok', 'en', 'variable.undefined', []), 'warning @1:1..1:4');
  Check('pos/bracket-span-before-trailing-comment',
        DiagPos(']/# c #/', 'en', 'bracket.unexpected-closing', []), 'error @1:1..1:2');
  { permutation.unknown-key uses a unique p+1+k .. p+1+b formula -- pin it so a future
    change to the config scan cannot silently misplace it. Key "foo" is columns 3..5. }
  Check('pos/perm-unknown-key',
        DiagPos('[<foo=1>]', 'en', 'permutation.unknown-key', []), 'error @1:3..1:6');
  { the conditional {?name? path is scanned separately from %var%; span is the {?name? head }
  Check('pos/undefined-conditional-head',
        DiagPos('{?missing?yes}', 'en', 'variable.undefined', []), 'warning @1:1..1:11');
end;

{ The whole directive list as `kind:name=value@L:C..L:C`, joined by ' | ' -- one string per
  document, so a case pins order, duplicates and spans together. }
function Directives(const tmpl: string): string;
var d: TSpDirectiveList; i: Integer;
begin
  Result := '';
  d := SpExtractDirectives(tmpl);
  try
    for i := 0 to d.Count - 1 do
    begin
      if i > 0 then Result := Result + ' | ';
      Result := Result + Format('%s:%s=%s@%d:%d..%d:%d', [d[i].Kind, d[i].Name, d[i].Value,
        d[i].Line, d[i].Column, d[i].EndLine, d[i].EndColumn]);
    end;
    if Result = '' then Result := '<none>';
  finally d.Free; end;
end;

{ Just the Text fields, pipe-joined -- what a host re-emits as a prelude. }
function DirectiveTexts(const tmpl: string): string;
var d: TSpDirectiveList; i: Integer;
begin
  Result := '';
  d := SpExtractDirectives(tmpl);
  try
    for i := 0 to d.Count - 1 do
    begin
      if i > 0 then Result := Result + ' | ';
      Result := Result + d[i].Text;
    end;
    if Result = '' then Result := '<none>';
  finally d.Free; end;
end;

{ SpExtractDirectives is the editor-side companion to SpExtract: same scans, but every
  OCCURRENCE, in order, with its source span, value and text. It has no counterpart in the
  PUBLIC counterpart in the reference (its parser has an internal occurrence list for
  #set/#def only: no includes, no spans, and its line count is over the STRIPPED text), so
  nothing here is measured against it -- the expectations come from the two
  contracts this port already holds: what the renderer treats as a directive (corpus-gated,
  and cross-checked against SpRender/SpExtract below) and the TSpDiag position contract
  (1-based, code-point columns, editor EOL, exclusive End*, source coordinates).

  The reason the API exists is the first case below: SpExtract deduplicates targets, so a
  host that substitutes #include by NAME cannot tell a commented-out occurrence from a live
  one and expands both -- and since comments do not nest, an included fragment carrying its
  own `/# ... #/` then escapes the comment it landed in. }
{ An UNTERMINATED `/#`. The reference strips with /\/#[\s\S]*?#\//g, so an opener with no
  closer is not a match and the text stays. This port used to drop from the `/#` to the end
  of the document, which was not cosmetic: it removed whole templates from the render and
  took their diagnostics with them, and it ate any ordinary URL carrying a fragment.

  Every expectation below was measured against @spintax/core on 2026-08-06, and the same
  run was checked by a 3000-input differential over a `/#`-heavy pool: zero differences in
  render and validate, against 1120 differences with the fix reverted. }
{ The definition graph: self-reference, circular reference, and the plural count-macro
  taint. The walk and the taint propagation were rewritten on 2026-08-06 for speed -- an
  indexed graph, a worklist over reverse edges instead of a fixpoint sweep, and cycle
  reachability computed once for the whole graph by an iterative colour walk. (A first
  round used a per-definition walk with a memo; it left a converging graph exponential and
  one big cycle quadratic, which a review found and a benchmark had not.) Diagnostics must
  be identical,
  which a 4000-document differential against the previous build asserts (0 differences,
  against 1944 / 817 / 799 for three control mutations). These few pin the shapes that
  differential exists to protect, so a later change trips a named test first. }
{ SpCompile / SpRenderCompiled: a template parsed once and rendered many times.

  A compiled template must produce exactly what SpRender produces from the same source,
  and rendering must not change it -- the node tree is reused, so a render that mutated it
  would poison every later one. Asserted here on the shapes with state, and separately by
  a 1500-template differential comparing both paths under the same seed with post-process
  on and off: 0 differences, and 0 for a second render of the same compiled template.
  Two control mutations of the new code give 385/109 and 4446/4225. }
{ A resolver whose content the test changes between renders, to prove a compiled parent
  does NOT freeze what its #include lines pull in. }
type
  TMutableResolver = class(TSpIncludeResolver)
  public
    Body: string;
    Hits: Integer;
    function Resolve(const Ref: string; out Text: string): Boolean; override;
  end;

function TMutableResolver.Resolve(const Ref: string; out Text: string): Boolean;
begin
  Inc(Hits);
  Result := Ref = 'child';
  if Result then Text := Body else Text := '';
end;

{ Three divergences the family is about to pin as fixtures, closed on 2026-08-06. Every
  expectation was measured against @spintax/core the same day, and each fix carries a
  differential with a control run that proves the harness can fail. }

{ 1. The malformed-directive shape test. `checkDirectives` splits on LF ALONE and left-trims
     SPACES AND TABS ALONE, where this port split on five terminators and used PHP's trim
     charlist. Both turned valid templates invalid -- a §3 verdict divergence.

     And the test itself is `DIRECTIVE_RE.test(trimmed)` with the regex `/gmu`, so under `m`
     the anchors still break on CR and the paragraph separators INSIDE the line: a
     well-formed directive after a CR satisfies the test and nothing is reported. }
procedure TestDirectiveShape;
const U2028 = {$IFDEF UNICODE} #$2028 {$ELSE} #$E2#$80#$A8 {$ENDIF};
begin
  { VT is not [ \t], so the line never starts with `#set ` and is no directive at all --
    which leaves `%x%` standing in text, hence the warning and nothing else }
  Check('dirshape/VT-is-not-blank', DiagCodes(#11'#set %x% = A', 'en'),
        'variable.undefined');
  Check('dirshape/NUL-is-not-blank', DiagCodes(#0'#set broken', 'en'), '');
  { the split is LF only: a CR or U+2028 does not start a new line for this scan }
  Check('dirshape/CR-does-not-split', DiagCodes('x'#13'#set broken', 'en'), '');
  Check('dirshape/U2028-does-not-split', DiagCodes('x' + U2028 + '#set broken', 'en'), '');
  { but a CRLF does, because the LF is there -- the CR merely stays on the line before }
  Check('dirshape/CRLF-splits', DiagCodes('x'#13#10'#set broken', 'en'), 'set.malformed');
  Check('dirshape/LF-splits', DiagCodes('x'#10'#set broken', 'en'), 'set.malformed');
  { the regex is multiline, so a good directive after a CR satisfies the test for the
    whole line and the malformed part before it is not reported }
  Check('dirshape/good-after-CR-satisfies-it',
        DiagCodes('#set broken'#13'#set %x% = A', 'en'), '');
  { the ordinary cases still report }
  Check('dirshape/plain-broken', DiagCodes('#set broken', 'en'), 'set.malformed');
  Check('dirshape/tab-indent-broken', DiagCodes(#9'#def broken', 'en'), 'def.malformed');
  Check('dirshape/empty-value-is-legal', DiagCodes('#set %x% =', 'en'), '');
end;

{ 2. Definitions are DEDUPLICATED BY NAME, last one winning, for the self-reference test,
     the cycle detection and the plural taint alike -- the reference builds a Map and
     overwrites.
     This port used every occurrence and resolved a name to the FIRST, which diverged in
     both directions: it invented diagnostics the reference does not give AND missed ones it
     does. The COUNT used to matter here too -- the reference did not deduplicate REFERENCES
     and returned from the current frame only, so one value naming another twice reported
     twice on top of its own. That was reversed on 2026-08-18 (spintax-js#59): one diagnostic
     per NAME. The check below keeps the old number in its comment. }
procedure TestDefinitionDedup;
begin
  { the shape the backlog reported: only the duplicate survives }
  Check('dedup/reported-shape',
        DiagCodes('#def %x% = #set %x% = '#10'#set %x% = A', 'en'),
        'definition.duplicate-name');
  { the surviving value decides, in both directions }
  Check('dedup/selfref-then-plain', DiagCodes('#set %x% = %x%'#10'#set %x% = B', 'en'),
        'definition.duplicate-name');
  Check('dedup/plain-then-selfref', DiagCodes('#set %x% = B'#10'#set %x% = %x%', 'en'),
        'definition.duplicate-name,variable.self-reference');
  Check('dedup/cycle-broken-by-last-def',
        DiagCodes('#set %a% = %b%'#10'#set %a% = plain'#10'#set %b% = %a%', 'en'),
        'definition.duplicate-name');
  Check('dedup/cycle-made-by-last-def',
        DiagCodes('#set %a% = plain'#10'#set %a% = %b%'#10'#set %b% = %a%', 'en'),
        'definition.duplicate-name,variable.circular-reference,variable.circular-reference');
  { THE REVERSAL, kept here rather than quietly edited. This pinned THREE until
    2026-08-18: the reference's walk did not deduplicate references and returned from the
    current frame only, so a value naming the same cyclic variable twice reported twice on
    top of its own diagnostic, and this port reproduced that count on purpose. The family
    dropped it in @spintax/core 0.6.0 (spintax-js#59) -- one diagnostic per NAME -- because
    per-path emission is exponential in a converging graph and re-walking every route IS
    the emission. Two now: one for %a%, one for %b%. }
  Check('dedup/repeated-reference-counts-once-per-name',
        DiagCodes('#set %a% = %b% %b%'#10'#set %b% = %a%', 'en'),
        'variable.circular-reference,variable.circular-reference');
  { the plural taint reads the same map: a middle definition holding an enumeration does
    not taint a name whose surviving value is a literal }
  Check('dedup/taint-uses-the-surviving-value',
        DiagCodes('#def %n% = plain'#10'#set %n% = {a|b}'#10'#set %n% = plain'#10 +
                  '{plural %n%:one|two}', 'en'),
        'definition.duplicate-name,definition.duplicate-name');
  Check('dedup/taint-still-fires',
        DiagCodes('#set %n% = {a|b}'#10'{plural %n%:one|two}', 'en'), 'plural.count-macro');
end;

{ 3. The permutation config extractors. MINSIZE_RE / MAXSIZE_RE / SEP_RE require the `=`,
     take the full ASCII `\s` around it, and are regexes -- so a candidate that fails is
     retried at the next position rather than ending the search. This port made the `=`
     optional, took only space and tab, and gave up after the first candidate.

     Reachable only once a real key has selected key form, which is why the v0.3.3 gate did
     not cover it. }
procedure TestPermConfigExtractors;
begin
  { a key word with no `=` is not a config -- it used to parse as maxsize=2 and render a
    random subset; now all three elements come out, joined by the sep that IS configured }
  Check('permcfg/key-without-equals-is-not-config',
        RenderFirst('[<sep="-" maxsize 2>a|b|c]'), 'b-c-a');
  { the whitespace around `=` is the ASCII \s set, VT, FF, CR and LF included }
  Check('permcfg/LF-around-equals', RenderFirst('[<minsize'#10'=2>a|b|c]'), 'b c');
  Check('permcfg/VT-around-equals', RenderFirst('[<sep'#11'="-">a|b]'), 'b-a');
  { a failed candidate does not end the search, exactly as a regex retries }
  Check('permcfg/second-candidate-wins', RenderFirst('[<sep=x sep="-">a|b]'), 'b-a');
  { and the closing quote is required, so an unterminated one is no config at all and the
    whole `<...>` stays content }
  Check('permcfg/unterminated-quote-is-content',
        RenderFirst('[<sep="X>a|b]'), 'b <sep="X>a');
  { the forms that already worked still do }
  Check('permcfg/plain-minsize', RenderFirst('[<minsize=2>a|b|c]'), 'b c');
  Check('permcfg/plain-sep', RenderFirst('[<sep=", ">a|b]'), 'b, a');

  { The GATE has a word boundary and the EXTRACTORS do not -- CONFIG_KEY_RE is
    /\b(?:minsize|maxsize|sep|lastsep)\s*=/i, MINSIZE_RE is /minsize\s*=\s*(\d+)/i with no
    \b at all. So a real key opens the door and a glued-on one then walks through it. It
    reads like an oversight in the reference and it is the contract: measured against
    @spintax/core on 2026-08-06 over 200 seeds, `[<sep="-" xmaxsize=1>a|b|c]` yields exactly
    the three single elements there -- one element, no separator -- and
    `[<minsize=2 xsep="-">a|b|c]` joins with "-" under every one of them. Both hold here.

    The minsize is what makes the second case an assertion rather than a coincidence: with
    maxsize the run can pick ONE element, and a single element prints the same whether the
    separator was read or not. }
  Check('permcfg/glued-key-is-still-a-value', RenderFirst('[<sep="-" xmaxsize=1>a|b|c]'), 'b');
  Check('permcfg/glued-sep-is-still-a-value', RenderFirst('[<minsize=2 xsep="-">a|b|c]'), 'b-c');
  { but the gate's boundary is real: with no unglued key anywhere, the whole string is the
    single-separator form and `xmaxsize=1` is the separator itself }
  Check('permcfg/glued-key-alone-is-a-separator',
        RenderFirst('[<xmaxsize=1>a|b]'), 'bxmaxsize=1a');
  { `sep` inside `lastsep` is not `sep` -- the reference's negative lookbehind }
  Check('permcfg/lastsep-is-not-sep', RenderFirst('[<lastsep=" and ">a|b]'), 'b and a');
end;

procedure TestCompiledTemplate;
var t: TSpTemplate; ctx: TSpContext; a, b: string; outs: TStringList; i: Integer;
    res: TMutableResolver; t2: TSpTemplate;
begin
  { the same seed through both paths must give the same bytes }
  t := SpCompile('{a|b} {c|d} {e|f}');
  try
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    ctx.Rng := TMulberry32Rng.Create(7);
    try a := SpRender('{a|b} {c|d} {e|f}', ctx); finally ctx.Rng.Free; end;
    ctx.Rng := TMulberry32Rng.Create(7);
    try b := SpRenderCompiled(t, ctx); finally ctx.Rng.Free; end;
    Check('compiled/same-seed-same-bytes', b, a);
    { and rendering it did not change it }
    ctx.Rng := TMulberry32Rng.Create(7);
    try b := SpRenderCompiled(t, ctx); finally ctx.Rng.Free; end;
    Check('compiled/reuse-is-unchanged', b, a);
  finally
    t.Free;
  end;

  { a #def resolves once per RENDER and must NOT be frozen at compile time: over many
    renders a compiled template still reaches both branches }
  t := SpCompile('#def %x% = {p|q}' + #10 + '%x%%x%');
  outs := TStringList.Create;
  try
    outs.Sorted := True; outs.Duplicates := dupIgnore;
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    for i := 1 to 400 do outs.Add(Trim(SpRenderCompiled(t, ctx)));
    Check('compiled/def-rerolls-per-render', outs.Text, 'pp' + sLineBreak + 'qq' + sLineBreak);
  finally
    outs.Free; t.Free;
  end;

  { a runtime variable outranks a definition of the same name -- the ordering is recomputed
    per render, so the same compiled template answers to different contexts }
  t := SpCompile('#def %x% = fromdef' + #10 + '%x%');
  try
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    Check('compiled/def-used-when-no-context', Trim(SpRenderCompiled(t, ctx)), 'fromdef');
    ctx.Vars := TStrMap.Create;
    try
      ctx.Vars.AddOrSetValue('x', 'fromhost');
      Check('compiled/context-outranks-the-def', Trim(SpRenderCompiled(t, ctx)), 'fromhost');
    finally
      ctx.Vars.Free; ctx.Vars := nil;
    end;
    { and the template is still good for the next caller }
    Check('compiled/still-good-after-a-context', Trim(SpRenderCompiled(t, ctx)), 'fromdef');
  finally
    t.Free;
  end;

  { a #set is a macro -- re-rolled at every reference, compiled or not }
  t := SpCompile('#set %y% = {p|q}' + #10 + '%y%%y%');
  outs := TStringList.Create;
  try
    outs.Sorted := True; outs.Duplicates := dupIgnore;
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    for i := 1 to 600 do outs.Add(Trim(SpRenderCompiled(t, ctx)));
    Check('compiled/set-is-still-a-macro', IntToStr(outs.Count), '4');
  finally
    outs.Free; t.Free;
  end;

  { comments and sentinels are stripped at compile time, once, with the same result }
  t := SpCompile('a /# gone #/ b');
  try
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    Check('compiled/comment-stripped-once', SpRenderCompiled(t, ctx), 'a  b');
  finally
    t.Free;
  end;

  { the handle cannot be invalid: a bare TSpTemplate.Create does not compile (the
    constructor takes the template), and a nil handle is a programmer error, not an
    empty render -- it used to return '' with no complaint }
  Inc(Checks);
  try
    SpRenderCompiled(nil, ctx);
    Inc(Failures); WriteLn('FAIL compiled/nil-handle-must-raise');
  except
    on E: ESpintax do ;
  end;

  { #include children are resolved at RENDER time, so a compiled parent must see the
    resolver's CURRENT answer, not the one it had when the parent was compiled }
  { the include anchors at a line start, like every other consumer of MatchIncludeAt }
  res := TMutableResolver.Create;
  t := SpCompile('before' + #10 + '#include "child"' + #10 + 'after');
  try
    ctx := Default(TSpContext); ctx.Locale := 'en'; ctx.PostProcess := False;
    ctx.IncludeResolver := res;
    res.Body := 'ONE';
    Check('compiled/include-resolved-at-render', Trim(SpRenderCompiled(t, ctx)),
          'before' + #10 + 'ONE' + #10 + 'after');
    res.Body := 'TWO';
    Check('compiled/include-not-frozen', Trim(SpRenderCompiled(t, ctx)),
          'before' + #10 + 'TWO' + #10 + 'after');
    { the child is a template too -- its own spin still runs, per render }
    res.Body := '{p|q}';
    outs := TStringList.Create;
    try
      outs.Sorted := True; outs.Duplicates := dupIgnore;
      for i := 1 to 300 do outs.Add(Trim(SpRenderCompiled(t, ctx)));
      Check('compiled/child-still-spins', outs.Text,
            'before' + #10 + 'p' + #10 + 'after' + sLineBreak +
            'before' + #10 + 'q' + #10 + 'after' + sLineBreak);
    finally
      outs.Free;
    end;
    { an unknown target is still the family's lenient empty string }
    t2 := SpCompile('x' + #10 + '#include "nope"' + #10 + 'y');
    try
      Check('compiled/unknown-include-is-empty', Trim(SpRenderCompiled(t2, ctx)),
            'x' + #10 + #10 + 'y');
    finally
      t2.Free;
    end;
  finally
    t.Free; res.Free;
  end;
end;

procedure TestGraphStress; forward;

procedure TestDefinitionGraph;
begin
  { a name that reaches no cycle is memoised -- a clean start must not silence a later
    definition that does sit on one }
  Check('graph/clean-then-cyclic',
        Verdict('#set %clean% = plain' + #10 +
                '#set %a% = %b%' + #10 + '#set %b% = %a%'), 'invalid');
  { And the cyclic pair is reported per DEFINITION, not once for the document -- measured
    against @spintax/core, which reports one per definition including a feeder that only
    reaches the cycle. DiagPos cannot express this: it returns the FIRST diagnostic with a
    code and stops, so a mutation that reports once passed it. Count them. }
  Check('graph/cycle-reported-at-each-definition',
        IntToStr(DiagCount('#set %a% = %b%' + #10 + '#set %b% = %a%', 'en',
                           'variable.circular-reference')), '2');
  Check('graph/cycle-reported-for-a-feeder-too',
        IntToStr(DiagCount('#set %f% = %a%' + #10 + '#set %a% = %b%' + #10 +
                           '#set %b% = %a%', 'en', 'variable.circular-reference')), '3');
  Check('graph/no-cycle-reports-none',
        IntToStr(DiagCount('#set %a% = %b%' + #10 + '#set %b% = plain', 'en',
                           'variable.circular-reference')), '0');
  { a direct self-loop is a self-reference, never a cycle }
  Check('graph/self-reference-not-circular',
        DiagPos('#set %a% = %a%', 'en', 'variable.self-reference', []), 'error @1:1..1:5');
  Check('graph/self-reference-alone-is-not-circular',
        DiagPos('#set %a% = %a%', 'en', 'variable.circular-reference', []), 'not-found');
  { taint reaches back along a chain of references, however long the chain }
  Check('graph/taint-propagates-down-a-chain',
        Verdict('#set %a% = %b%' + #10 + '#set %b% = %c%' + #10 +
                '#set %c% = {x|y}' + #10 + '{plural %a%: one|two}'), 'invalid');
  { and stops where the chain does }
  Check('graph/taint-stops-at-a-plain-value',
        Verdict('#set %a% = %b%' + #10 + '#set %b% = plain' + #10 +
                '{plural %a%: one|two}'), 'valid');
  TestGraphStress;
end;

{ The two shapes the cycle pass is worst on, both built here rather than described, because
  the first version of the faithful walk was recursive over strings and neither shape was in
  the suite: a cycle of 6 400 took 99 SECONDS and 6 400 stack frames.

  THE SECOND COUNT REVERSED on 2026-08-18 and the old one is left in this comment on
  purpose. Both were the reference's, measured 2026-08-06: a cycle of N gave N, and the
  converging DAG gave 512 / 8 192 / 131 072 / 2 097 152 at 8 / 12 / 16 / 20 levels from a
  document never exceeding 507 bytes. That exponential was the CONTRACT then -- the walk
  cannot be cheaper than its own output -- and it is what the family dropped in
  @spintax/core 0.6.0 (spintax-js#59): one diagnostic per NAME, because 547 bytes took the
  live /validate-template out with HTTP 503 and no bound can be put on an emission that is
  itself the re-walking of every route. Measured here before the change: 2 097 152
  diagnostics in 7 949 ms at 20 levels, and 22 in about a millisecond after.

  The cycle-of-N count did NOT move: one per name is what it always gave there. The sizes
  stay large enough to time out or overflow a walk that regresses. }
procedure TestGraphStress;
const CYCLE_N = 2000; DAG_LEVELS = 8; DEEP_LEVELS = 20;
var i: Integer; doc: string;
begin
  doc := '';
  for i := 1 to CYCLE_N do
    doc := doc + Format('#set %%v%d%% = %%v%d%%'#10, [i, (i mod CYCLE_N) + 1]);
  Check('graph/long-cycle-reports-one-per-definition',
        IntToStr(DiagCount(doc, 'en', 'variable.circular-reference')), IntToStr(CYCLE_N));

  { every node reaches the cycle, so `reaches` prunes nothing -- the shape whose ROUTES are
    exponential, and the one an unmeasured "linear" claim missed. Per name it is one
    diagnostic for each of c1, c2 and the eight DAG levels. }
  doc := '#set %c1% = %c2%'#10'#set %c2% = %c1%'#10;
  for i := DAG_LEVELS downto 1 do
    if i = DAG_LEVELS then doc := doc + Format('#set %%d%d%% = %%c1%% %%c2%%'#10, [i])
    else doc := doc + Format('#set %%d%d%% = %%d%d%% %%d%d%%'#10, [i, i + 1, i + 1]);
  Check('graph/converging-dag-counts-every-name',
        IntToStr(DiagCount(doc, 'en', 'variable.circular-reference')),
        IntToStr(DAG_LEVELS + 2));

  { The corpus fixture `validate/cycle-diamond-terminates` itself, built character for
    character -- 507 bytes, d0..d19 over a two-cycle, %d19% as the body -- because that case
    can only gate that the engine ANSWERS: expected diagnostics are matched as a SUBSET
    there. The COUNT is gated here, which is what the family asked each engine to do for
    itself.

    It is the size at which per-path emission was not merely slow but unusable: 2 097 152
    diagnostics in 7 949 ms on this engine, HTTP 503 from the reference deployment.
    Twenty-two names, so twenty-two diagnostics, in about a millisecond. }
  doc := '#set %c1% = %c2%'#10'#set %c2% = %c1%'#10'#set %d0% = %c1% %c1%'#10;
  for i := 1 to DEEP_LEVELS - 1 do
    doc := doc + Format('#set %%d%d%% = %%d%d%% %%d%d%%'#10, [i, i - 1, i - 1]);
  doc := doc + '%d' + IntToStr(DEEP_LEVELS - 1) + '%';
  Check('graph/deep-diamond-is-one-per-name-not-one-per-route',
        IntToStr(DiagCount(doc, 'en', 'variable.circular-reference')),
        IntToStr(DEEP_LEVELS + 2));
end;

procedure TestUnterminatedComment;
begin
  { the opener with no closer survives, wherever it sits }
  Check('comment/unterminated-tail', RenderFirst('price /# note'), 'price /# note');
  Check('comment/unterminated-midword', RenderFirst('a/#b c'), 'a/#b c');
  Check('comment/unterminated-alone', RenderFirst('x /# y'), 'x /# y');
  { the everyday shape this cost in practice }
  Check('comment/fragment-url', RenderFirst('see http://example.com/#top now'),
        'see http://example.com/#top now');
  { a lone closer was never a comment and is unchanged }
  Check('comment/lone-closer', RenderFirst('a #/ b'), 'a #/ b');

  { a TERMINATED comment is still stripped, and still non-greedy to the FIRST closer }
  Check('comment/terminated-still-stripped', RenderFirst('a /#b#/ c'), 'a  c');
  Check('comment/first-opener-wins', RenderFirst('a /#b /#c#/ d'), 'a  d');
  { and scanning resumes after the failed opener, so a later good comment still matches }
  Check('comment/good-then-unterminated', RenderFirst('a /# b #/ c /# d'), 'a  c /# d');

  { the verdict this moved: the swallowed text took its diagnostics with it }
  Check('comment/unterminated-keeps-diagnostics', Verdict('/#' + #10 + '{a'), 'invalid');
  { and the position map still reports SOURCE coordinates across the surviving opener --
    line 2, not line 1, which is what an editor draws on }
  Check('comment/unterminated-locates-them',
        DiagPos('/#' + #10 + '{a', 'en', 'bracket.unclosed', []), 'error @2:1..2:2');
  { and a terminated one still hides what it contains }
  Check('comment/terminated-still-hides-them', Verdict('/#' + #10 + '{a#/'), 'valid');
end;

procedure TestExtractDirectives;
const
  U2028 = {$IFDEF UNICODE} #$2028 {$ELSE} #$E2#$80#$A8 {$ENDIF};
  U2029 = {$IFDEF UNICODE} #$2029 {$ELSE} #$E2#$80#$A9 {$ENDIF};
  { U+E000, the first reserved sentinel, spelled per string width like the engine's own. }
  SENT = {$IFDEF UNICODE} #$E000 {$ELSE} #$EE#$80#$80 {$ENDIF};
begin
  { Source order, all three kinds, spans covering the directive's line. }
  Check('dir/three-kinds',
        Directives('#set %a% = 1'#10'#def %b% = x'#10'#include "frag"'),
        'set:a=1@1:1..1:13 | def:b=x@2:1..2:13 | include:frag=@3:1..3:16');

  { THE case. Same target commented out and live: SpExtract sees one entry, this sees the
    live occurrence only, at its source line. }
  Check('dir/commented-and-live-include',
        Directives('/#'#10'#include "frag"'#10'#/'#10'#include "frag"'),
        'include:frag=@4:1..4:16');
  Check('dir/commented-and-live-include-vs-extract',
        Includes('/#'#10'#include "frag"'#10'#/'#10'#include "frag"'), 'frag');

  { Occurrences are NOT deduplicated -- that is the difference from SpExtract. }
  Check('dir/duplicates-kept',
        Directives('#include "a"'#10'#include "a"'),
        'include:a=@1:1..1:13 | include:a=@2:1..2:13');
  Check('dir/duplicates-deduped-by-extract', Includes('#include "a"'#10'#include "a"'), 'a');

  { A #set inside a block comment is not a directive -- the renderer never sees it, so a
    prelude built from this list cannot smuggle it into scope. }
  Check('dir/set-inside-comment', Directives('/#'#10'#set %x% = A'#10'#/'#10'[%x%]'), '<none>');

  { A comment on the same line shrinks the span to what survived it: replacing the span
    leaves the comment where it was. }
  Check('dir/comment-before-on-line', Directives('/# c #/#set %a% = 1'),
        'set:a=1@1:8..1:20');
  { ...and a trailing comment does not stretch the end across it. }
  Check('dir/comment-after-on-line', Directives('#set %a% = 1 /# c #/'),
        'set:a=1@1:1..1:14');

  { CRLF and a bare CR -- the terminators an editor actually produces -- end a directive
    line AND advance Line, because the engine's line model and the editor's agree on them. }
  Check('dir/crlf-and-cr-lines',
        Directives('#set %a% = 1'#13#10'#include "b"'#13'#set %c% = 3'),
        'set:a=1@1:1..1:13 | include:b=@2:1..2:13 | set:c=3@3:1..3:13');

  { U+2028/9 are where the two models part, and this is the only place that shows it: they
    END a directive (five terminators, TestLineTerminators pins that for render/validate)
    but do NOT advance Line, which follows the editor EOL contract of TSpDiag. So two
    directives, ONE line, the second at the column just past the separator -- which is what
    an editor that does not break on U+2028 will draw. }
  Check('dir/u2028-splits-directives-not-lines',
        Directives('#set %a% = 1' + U2028 + '#set %b% = 2'),
        'set:a=1@1:1..1:13 | set:b=2@1:14..1:26');
  Check('dir/u2029-splits-directives-not-lines',
        Directives('#set %a% = 1' + U2029 + '#set %b% = 2'),
        'set:a=1@1:1..1:13 | set:b=2@1:14..1:26');

  { Columns are code points: "ЖЖЖ" is 3 characters and 6 UTF-8 bytes, so the line ends at
    column 15, not 18. A byte column fails this. }
  Check('dir/cyrillic-value-column', Directives('#set %a% = ЖЖЖ'),
        'set:a=ЖЖЖ@1:1..1:15');

  { Macro names are lower-cased (that is how directives are keyed); an include target is
    verbatim: a slug is a host identifier, compared exactly here and against KnownIncludes
    (v0.2.2), where every variable name this unit reports is case-folded. }
  Check('dir/name-case', Directives('#set %Name% = 1'#10'#include "Frag"'),
        'set:name=1@1:1..1:16 | include:Frag=@2:1..2:16');

  { Line-anchoring, exactly as SpExtract and the renderer apply it. }
  Check('dir/inline-include-is-not-a-directive',
        Directives('before #include "frag" inline'), '<none>');
  Check('dir/indented-include', Directives('   #include "f"'),
        'include:f=@1:1..1:16');
  Check('dir/unquoted-include-ignored', Directives('#include frag'), '<none>');
  { An #include inside a #def value is a def -- validate flags it as def.include-in-value,
    and a host must not expand it. }
  Check('dir/include-in-def-value', Directives('#def %x% = #include "a"'),
        'def:x=#include "a"@1:1..1:24');
  { Malformed directives are body text, not directives (validate flags set.malformed). }
  Check('dir/malformed-set-is-not-a-directive', Directives('#set broken'), '<none>');
  Check('dir/empty-input', Directives(''), '<none>');

  { Text is the line the RENDERER consumed: comments already removed, no terminator. A host
    re-emits these as a prelude instead of re-spelling the grammar. }
  Check('dir/text-is-the-stripped-line', DirectiveTexts('/# c #/#set %a% = 1'),
        '#set %a% = 1');
  Check('dir/text-keeps-both-lines',
        DirectiveTexts('#set %a% = 1'#10'noise'#10'#def %b% = 2'),
        '#set %a% = 1 | #def %b% = 2');

  { A RAW reserved sentinel in author markup. Until @spintax/core 0.14.0 this list and SpRender
    disagreed on it in both directions -- SpRender deleted U+E000..U+E005 BEFORE stripping
    comments, this scan read the source as written -- and the reference's extract and
    validate diverged from its render in the same two ways. Since 0.14.0 every reader takes
    ONE projection of the source (ProjectSource): openers are found in the source as written
    and the reserved code points are stripped from the text between them. So the sentinel
    no longer hides a directive from anyone, and it forges a comment for no one; the list
    and the renderer agree, and both agree with the reference (its extract reports `x` as a
    set on both inputs, its render gives what the render halves below pin).

    The render half of each pair is the control: it shows what the renderer does, so the
    list's answer is checked against it rather than against itself. }
  Check('dir/raw-sentinel-does-not-hide-a-directive',
        Directives('#se' + SENT + 't %x% = A'#10'%x%'), 'set:x=A@1:1..1:14');
  Check('dir/raw-sentinel-does-not-hide-a-directive-render',
        RenderFirst('#se' + SENT + 't %x% = A'#10'%x%'), #10'A');
  Check('dir/raw-sentinel-forges-no-comment',
        Directives('/' + SENT + '# c'#10'#set %x% = A'#10'#/%x%'), 'set:x=A@2:1..2:13');
  Check('dir/raw-sentinel-forges-no-comment-render',
        RenderFirst('/' + SENT + '# c'#10'#set %x% = A'#10'#/%x%'), '/# c'#10#10'#/A');

  { An #include whose gap swallowed the terminator is ONE occurrence spanning two source
    lines, and the span is the match rather than the first line -- a host replacing it by
    span has to remove both halves or it leaves a stray `"frag"` behind. }
  Check('dir/include-across-lines',
        Directives('#include'#10'"frag"'), 'include:frag=@1:1..2:7');

  { ...but the match end is NOT always the span end. The trailing whitespace class holds CR,
    so a CRLF-terminated include line matches through the CR and ends between it and the LF
    -- a position the editor line model cannot name, and one that puts the line's own
    terminator into the span. Span and Text exclude terminators, so the CR goes back: a host
    replacing this span must not swallow the line break. Compare the bare-CR line, which
    never had the problem. }
  Check('dir/include-crlf-span-excludes-the-cr',
        Directives('A'#13#10'#include "f"'#13#10'B'), 'include:f=@2:1..2:13');
  Check('dir/include-crlf-text-excludes-the-cr',
        DirectiveTexts('A'#13#10'#include "f"'#13#10'B'), '#include "f"');
  Check('dir/include-cr-span',
        Directives('A'#13'#include "f"'#13'B'), 'include:f=@2:1..2:13');

  { The occurrence half of anchor/match-swallows-the-next-line-start: the swallowed line
    start is not a second occurrence, and the span runs to the end of the match -- the last
    matched character is the third space on line 2 (column 13), so the exclusive end is
    2:14, not the start of line 3. Hand-derived and then checked against the scan; the first
    expectation written here said 3:1 and was wrong. }
  Check('dir/swallowed-line-start-is-one-occurrence',
        Directives('#include "a'#10'#include "   '#10'b"'#10),
        'include:a'#10'#include =@1:1..2:14');
end;

{ ─── @spintax/core 0.13.0 + 0.14.0 (issue #10) ──────────────────────────────── }

{ One render with everything a check below may need. names/values become the runtime
  context; Res, when not nil, is the include resolver. First-option RNG. }
function RenderX(const tmpl, locale: string; PostProcess: Boolean;
  const names, values: array of string; Res: TSpIncludeResolver): string;
var ctx: TSpContext; i: Integer;
begin
  ctx := Default(TSpContext);
  ctx.Locale := locale;
  ctx.PostProcess := PostProcess;
  ctx.Rng := TFirstRng.Create;
  ctx.IncludeResolver := Res;
  ctx.Vars := TStrMap.Create;
  try
    for i := 0 to High(names) do ctx.Vars.Add(names[i], values[i]);
    Result := SpRender(tmpl, ctx);
  finally
    ctx.Rng.Free; ctx.Vars.Free;
  end;
end;

function RenderLoc(const tmpl, locale: string; PostProcess: Boolean): string;
begin
  Result := RenderX(tmpl, locale, PostProcess, [], [], nil);
end;

{ The 0.13.0 post-process beyond the corpus: Turkish and Azerbaijani capital U+0130 at every
  capitalizer (sentence start, after punctuation, after a block tag, after a line break,
  behind a Spanish opener), the locale reading (case, region, a longer tag that is not tr),
  dotless U+0131 still to I, nothing under postProcess off; dot tokens with trailing
  punctuation, inside a construct, in Cyrillic, and the shapes that are NOT one. Every
  expectation is the reference's answer (@spintax/core 0.14.0 source, 2026-12-09), and the
  same inputs differ from it on the commit before this one. }
procedure TestTurkicAndDotTokens;
var DI, DS: string;
begin
  DI := SpCodePointToStr($0130);   { İ }
  DS := SpCodePointToStr($015F);   { ş }
  Check('tr/sentences', RenderLoc('istanbul. iyi! ilk? ' + SpCodePointToStr($0131) + 'rmak', 'tr', True),
        DI + 'stanbul. ' + DI + 'yi! ' + DI + 'lk? Irmak');
  Check('tr/block-tags', RenderLoc('<p>istanbul</p><li>iyi</li>', 'tr', True),
        '<p>' + DI + 'stanbul</p><li>' + DI + 'yi</li>');
  Check('tr/line-breaks', RenderLoc('a'#10'istanbul'#10#10'izmir', 'tr', True),
        'A'#10 + DI + 'stanbul'#10#10 + DI + 'zmir');
  Check('tr/behind-spanish-openers',
        RenderLoc(SpCodePointToStr($BF) + 'iyi? ' + SpCodePointToStr($A1) + 'ilk!', 'tr', True),
        SpCodePointToStr($BF) + DI + 'yi? ' + SpCodePointToStr($A1) + DI + 'lk!');
  { a two-byte capital for a one-byte letter, four times in one text: every later
    capitalizer still lands on its own letter }
  Check('tr/length-change-keeps-positions', RenderLoc('iyi. iyi. iyi. iyi', 'tr', True),
        DI + 'yi. ' + DI + 'yi. ' + DI + 'yi. ' + DI + 'yi');
  Check('tr/single-letter-is-an-abbreviation', RenderLoc('i. i. i', 'tr', True), 'i. i. i');
  Check('tr/upper-case-locale', RenderLoc('istanbul', 'TR', True), DI + 'stanbul');
  Check('az/script-and-region', RenderLoc('i' + DS, 'az-Latn-AZ', True), DI + DS);
  Check('tr/longer-tag-is-not-turkic', RenderLoc('istanbul', 'trk', True), 'Istanbul');
  Check('tr/english-unchanged', RenderLoc('istanbul', 'en', True), 'Istanbul');
  Check('tr/postprocess-off', RenderLoc('istanbul. iyi', 'tr', False), 'istanbul. iyi');

  Check('dottok/trailing-punctuation-released',
        RenderLoc('use .5. then .NET, and .a-b_c!', 'en', True), 'Use .5. Then .NET, and .a-b_c!');
  Check('dottok/inside-an-enumeration', RenderLoc('pick {.env|x} now', 'en', True), 'Pick .env now');
  Check('dottok/lone-dots-are-sentence-ends', RenderLoc('a . b and . and .', 'en', True),
        'A. B and. And.');
  Check('dottok/cyrillic',
        RenderLoc(U([$0444, $0430, $0439, $043B, $20, $2E, $0440, $0444, $20, $0438, $20, $2E, $35]), 'ru', True),
        U([$0424, $0430, $0439, $043B, $20, $2E, $0440, $0444, $20, $0438, $20, $2E, $35]));
  Check('dottok/after-nbsp', RenderLoc('x' + SpCodePointToStr($A0) + '.net y', 'en', True),
        'X' + SpCodePointToStr($A0) + '.net y');
  Check('dottok/a-mark-is-no-letter', RenderLoc('x .' + SpCodePointToStr($0301) + 'a y', 'en', True),
        'X. ' + SpCodePointToStr($0301) + 'a y');
  Check('dottok/after-an-email', RenderLoc('mail a@b.co .env', 'en', True), 'Mail a@b.co .env');
  Check('uri/bare-ftp-before-a-dot', RenderLoc('use ftp://. ok', 'en', True), 'Use ftp://. Ok');
  Check('uri/bare-http-in-quotes', RenderLoc('"http://" is it', 'en', True), '"http://" is it');
end;

{ ASCII text the post-process WOULD change if it saw it -- a lower-case sentence start after
  `. `, a space before a comma, a doubled space, a GSA macro's `D:` and `,1,S` -- plus every
  construct the parser would read. n characters, cut from a repeating piece. }
function SpanBait(n: Integer): string;
const piece = 'x. y ,z  w D:\kw.txt,1,S {a|b} [c] %v% #set ';
var buf: TStringBuilder;
begin
  buf := TStringBuilder.Create;
  try
    while buf.Length < n do buf.Append(piece);
    Result := Copy(buf.ToString, 1, n);
  finally
    buf.Free;
  end;
end;

function DiagsAt(const tmpl: string): string;
var d: TSpDiagList; i: Integer;
begin
  Result := '';
  d := SpValidate(tmpl, 'en', nil, nil);
  try
    for i := 0 to d.Count - 1 do
    begin
      if Result <> '' then Result := Result + ' ';
      Result := Result + Format('%s@%d:%d..%d:%d',
        [d[i].Code, d[i].Line, d[i].Column, d[i].EndLine, d[i].EndColumn]);
    end;
  finally d.Free; end;
end;

function ExtractIncludes(const tmpl: string): string;
var ex: TExtractResult;
begin
  ex := SpExtract(tmpl);
  try
    Result := ex.Includes.CommaText + ' refs=' + ex.Refs.CommaText + ' sets=' + ex.Sets.CommaText;
  finally
    ex.Refs.Free; ex.Sets.Free; ex.Defs.Free; ex.Includes.Free;
  end;
end;

{ The 0.14.0 verbatim span on the surfaces the corpus cannot reach. Render, validate and
  extract expectations are the reference's answers (@spintax/core 0.14.0 source, 2026-12-09)
  -- positions included, which happen to agree on these ASCII inputs. SpExtractDirectives,
  SpRenderCompiled, the malformed-UTF-8 byte and the sizes are this port's own surfaces. }
procedure TestVerbatimSpans;
var res: TMapResolver; sent, tok, big, t, want, first: string; i: Integer;
    tpl: TSpTemplate; ctx: TSpContext;
begin
  sent := U([$E000, $E001, $E002, $E003, $E004, $E005]);
  tok := U([$F0000, $F1000, $F1061, $F0001]);   { a well-formed token for `a` }

  { the neutralize sentinels inside a span are content: back unchanged, after the restore
    that would otherwise turn them into braces -- with the post-process on and off }
  Check('verbatim/sentinels-inside-pp-on', RenderLoc('a /!' + sent + '!/ b', 'en', True),
        'A ' + sent + ' b');
  Check('verbatim/sentinels-inside-pp-off', RenderLoc('a /!' + sent + '!/ b', 'en', False),
        'a ' + sent + ' b');
  Check('verbatim/sentinels-outside-stripped', RenderLoc('a ' + sent + 'b', 'en', False), 'a b');

  { a forged token is stripped from the template, and from a runtime value -- one reaching
    an #include child included }
  Check('verbatim/forged-token-in-template', RenderLoc('x' + tok + 'y', 'en', False), 'xy');
  res := TMapResolver.Create;
  try
    res.Put('c', 'x %v% y');
    res.Put('a', 'A');
    res.Put('loop', 'X'#10'#include "/!loop!/"');
    Check('verbatim/forged-token-in-a-value-reaching-a-child',
          RenderX('#include "c"', 'en', False, ['v'], ['a' + tok + 'b'], res), 'x ab y');
    { the ref reaches the resolver decoded, and the cycle check compares the decoded ref }
    Check('verbatim/include-ref-decoded', RenderX('#include "/!a!/"', 'en', False, [], [], res), 'A');
    Check('verbatim/include-cycle-through-a-decoded-ref',
          RenderX('#include "loop"', 'en', False, [], [], res), 'X'#10);
  finally
    res.Free;
  end;

  { a span in a #def is rolled once and comes out whole at every reference; in a plural form
    slot it is one form (its `|` splits nothing) }
  Check('verbatim/span-in-a-def', RenderLoc('#def %d% = {/!{p}!/|q}'#10'%d% %d%', 'en', False),
        #10'{p} {p}');
  Check('verbatim/span-in-a-plural-form', RenderLoc('{plural 2: /!a|b!/|many}', 'en', False), 'many');
  Check('verbatim/postprocess-around-spans',
        RenderLoc('hello./!world!/ /!npm!/ is. /!x!/', 'en', True), 'Hello. world npm is. x');
  Check('verbatim/astral-and-cyrillic-content',
        RenderLoc('/!' + U([$1F600, $20, $0416, $0443, $043A, $2E, $20, $044F]) + '!/', 'ru', True),
        U([$1F600, $20, $0416, $0443, $043A, $2E, $20, $044F]));

  { a compiled template carries its tokens: rendered twice, the same span both times }
  tpl := SpCompile('/!{a|b}!/ {c|d} /!%x%!/');
  try
    ctx := Default(TSpContext);
    ctx.Locale := 'en';
    ctx.Rng := TFirstRng.Create;
    try
      first := SpRenderCompiled(tpl, ctx);
      Check('verbatim/compiled-first-render', first, '{a|b} c %x%');
      Check('verbatim/compiled-second-render', SpRenderCompiled(tpl, ctx), first);
    finally
      ctx.Rng.Free;
    end;
  finally
    tpl.Free;
  end;

  { validate: one verbatim.unclosed however many openers are unclosed, at the first; its
    position after a comment; a diagnostic after a multi-line span at SOURCE coordinates;
    nothing for brackets inside a span; an unclosed opener does not hide a later comment }
  Check('verbatim/unclosed-once', DiagsAt('/! a /! b /! c'), 'verbatim.unclosed@1:1..1:3');
  Check('verbatim/unclosed-after-a-comment', DiagsAt('/# x'#10'y #/ z /! w'),
        'verbatim.unclosed@2:8..2:10');
  Check('verbatim/position-after-a-span', DiagsAt('/!ab'#10'cd!/ {x'), 'bracket.unclosed@2:6..2:7');
  Check('verbatim/brackets-inside-raise-nothing', DiagsAt('a /!{[!/ b'), '');
  Check('verbatim/unclosed-then-comment',
        DiagsAt('a /! b /# c #/ {x'), 'bracket.unclosed@1:16..1:17 verbatim.unclosed@1:3..1:5');
  Check('verbatim/unclosed-is-a-warning', DiagsIn('/! x', 'en'), 'valid: verbatim.unclosed/warning');

  { extract: an include ref decoded, and two spellings of one target are one entry; nothing
    inside a span is a reference or a definition }
  Check('verbatim/extract-includes-decoded',
        ExtractIncludes('#include "/!a!/"'#10'#include "a"'#10'#include "/!{b}!/"'),
        'a,{b} refs= sets=');
  Check('verbatim/extract-hides-span-content',
        ExtractIncludes('#set %s% = /!%r%!/'#10'/!#set %h% = 1'#10'%q%!/ %v%'), ' refs=v sets=s');

  { SpExtractDirectives: a value and a line RESPELLED as the author wrote them, a span
    across a #set line kept whole, a directive inside a span not reported, an include target
    decoded -- and the respelled Text re-parses to the same render }
  Check('verbatim/directives-value-respelled',
        Directives('#set %x% = a /!{b}!/ c'), 'set:x=a /!{b}!/ c@1:1..1:23');
  Check('verbatim/directives-span-across-the-line',
        DirectiveTexts('#set %x% = /!a'#10'b!/'#10'x'), '#set %x% = /!a'#10'b!/');
  Check('verbatim/directives-inside-a-span-not-reported',
        Directives('/!#set %x% = 1'#10'#def %y% = 2!/'), '<none>');
  Check('verbatim/directives-include-target-decoded',
        Directives('#include "/!a!/"'), 'include:a=@1:1..1:17');
  Check('verbatim/directives-text-re-emits',
        RenderLoc(DirectiveTexts('#set %x% = /!{b}!/') + #10'%x%', 'en', False), #10'{b}');

  { a byte of malformed UTF-8 inside a span comes back as that byte: this port carries it as
    a private pair, since it is no code point. UTF-8 builds only. }
  {$IFNDEF UNICODE}
  Check('verbatim/malformed-utf8-byte-kept',
        RenderLoc('a /!x'#$85'y'#$C3'!/ b', 'en', True), 'A x'#$85'y'#$C3' b');
  {$ENDIF}

  { SIZE. 100 000 characters in a span broke the PHP engines (spintax/core 0.14.2). The
    content is bait the post-process would change, and it must come back byte for byte, with
    the stage on and off, alone and three to a document. Timing lives in the commit that
    added this; these assert the bytes, in both builds. }
  big := SpanBait(100000);
  Check('verbatim/100k-span-pp-on', RenderLoc('See /!' + big + '!/ now', 'en', True),
        'See ' + big + ' now');
  Check('verbatim/100k-span-pp-off', RenderLoc('See /!' + big + '!/ now', 'en', False),
        'See ' + big + ' now');
  Check('verbatim/three-100k-spans', RenderLoc('/!' + big + '!/ and /!' + big + '!/ and /!' + big + '!/',
        'en', True), big + ' and ' + big + ' and ' + big);
  t := '';
  want := '';
  for i := 1 to 2000 do
  begin
    t := t + 'a /!{x}!/ ';
    want := want + 'a {x} ';
  end;
  Check('verbatim/2000-small-spans', RenderLoc(t, 'en', False), want);

  { Rule 7a: the expansion budget charges a token as its CONTENT. Five references to a 100 KB
    span in a #set are 500 KB of output, inside the 1 MB budget -- but 4 MB of token, so a
    budget charged on the encoding stops after the second and leaves `%x%` in the text
    (measured: swapping BudgetLength for Length fails this check). }
  Check('verbatim/budget-charges-the-content',
        RenderLoc('#set %x% = /!' + big + '!/'#10'%x%|%x%|%x%|%x%|%x%', 'en', False),
        #10 + big + '|' + big + '|' + big + '|' + big + '|' + big);
end;

begin
  {$IFDEF FPC}
  DefaultSystemCodePage := CP_UTF8;
  SetTextCodePage(Output, CP_UTF8);
  {$ENDIF}

  TestLineTerminators;
  TestNilRng;
  TestSeededRng;
  TestPermutationConfig;
  TestPluralFallbacks;
  TestClosers;
  TestPluralLocaleMissing;
  TestPluralFormCounting;
  TestConditionalTruthiness;
  TestRenderExpansionBudget;
  TestSplice;
  TestSingleOptionDraw;
  TestIncludes;
  TestIncludeAnchor;
  TestIncludeResolver;
  TestKnownVariables;
  TestUnicodeTables;
  TestEncoding;
  TestDecoderContract;
  TestCaseFolding;
  TestPostProcess;
  TestNulInInput;
  TestDiagPositions;
  TestDirectiveShape;
  TestDefinitionDedup;
  TestPermConfigExtractors;
  TestCompiledTemplate;
  TestDefinitionGraph;
  TestUnterminatedComment;
  TestExtractDirectives;
  TestTurkicAndDotTokens;
  TestVerbatimSpans;

  Writeln(Format('local tests: %d checks, %d failed', [Checks, Failures]));
  if Failures > 0 then ExitCode := 1;
end.
