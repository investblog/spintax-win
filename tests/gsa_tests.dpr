{ Assertions for the optional GSA dialect front end (src/Spintax.Gsa.pas).

  Separate from local_tests.dpr on purpose: that suite gates the ENGINE against surfaces no
  corpus fixture can express, and the dialect is not part of the engine's contract.

  THE LESSON THIS SUITE IS SHAPED BY. Its first version asserted almost entirely on what
  the converter WRITES. Three defects hid in the gap between that and what the engine then
  RENDERS: a macro whose brackets were eaten, and two block forms that were "left exactly
  as written" in the template and came out of SpRender as a random branch with the tag
  still attached. Text-of-conversion checks are the exception here now; the rule is
  convert-then-render, because that is the only thing a host actually sees.

  Every expectation traces to the macro guide:
  https://docu.gsa-online.de/search_engine_ranker/macro_guide }
program gsa_tests;

{$mode delphi}{$H+}

uses
  SysUtils, Classes, Spintax, Spintax.Gsa;

var
  Checks: Integer = 0;
  Failed: Integer = 0;

procedure Check(const What, Got, Want: string);
begin
  Inc(Checks);
  if Got <> Want then
  begin
    Inc(Failed);
    WriteLn('FAIL ', What);
    WriteLn('  got  [', Got, ']');
    WriteLn('  want [', Want, ']');
  end;
end;

procedure CheckTrue(const What: string; Cond: Boolean);
begin
  Inc(Checks);
  if not Cond then
  begin
    Inc(Failed);
    WriteLn('FAIL ', What);
  end;
end;

{ Convert only, for the few checks that are genuinely about the emitted text. }
function Conv(const Src: string): string;
var vars: TStrMap; unsup: TStringList;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    Result := SpGsaToSpintax(Src, vars, unsup);
  finally
    vars.Free; unsup.Free;
  end;
end;

{ Convert and render, the way a host must: the lifted variables go into the context. }
function ConvRender(const Src: string; PostProc: Boolean): string;
var vars: TStrMap; unsup: TStringList; ctx: TSpContext;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    ctx := Default(TSpContext);
    ctx.PostProcess := PostProc;
    ctx.Vars := vars;
    Result := SpRender(SpGsaToSpintax(Src, vars, unsup), ctx);
  finally
    vars.Free; unsup.Free;
  end;
end;

{ The text of every block the converter refused, joined for comparison. }
function Refused(const Src: string): string;
var vars: TStrMap; unsup: TStringList; i: Integer;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    SpGsaToSpintax(Src, vars, unsup);
    Result := '';
    for i := 0 to unsup.Count - 1 do
      Result := Result + unsup.ValueFromIndex[i] + ';';
  finally
    vars.Free; unsup.Free;
  end;
end;

{ Renders many times and collects the DISTINCT outputs, sorted. The only honest assertion
  about a random construct is on the SET of reachable outputs, never on one sample.

  Outputs are trimmed: the converter appends its `#def` lines, and a directive leaves its
  line break behind by the family's rule. That artifact is pinned once, in TestArtifacts. }
procedure Outcomes(const Src: string; Iters: Integer; PostProc: Boolean; into: TStringList);
var vars: TStrMap; unsup: TStringList; ctx: TSpContext; i: Integer; tmpl: string;
begin
  into.Clear;
  into.Sorted := True;
  into.Duplicates := dupIgnore;
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax(Src, vars, unsup);
    ctx := Default(TSpContext);
    ctx.PostProcess := PostProc;
    ctx.Vars := vars;
    for i := 1 to Iters do
      into.Add(Trim(SpRender(tmpl, ctx)));
  finally
    vars.Free; unsup.Free;
  end;
end;

{ Convert, render many times, and assert the output is the input every time -- for
  everything that must come through the engine untouched. }
procedure CheckVerbatim(const What, Src: string);
var outs: TStringList;
begin
  outs := TStringList.Create;
  try
    Outcomes(Src, 300, False, outs);
    Inc(Checks);
    if (outs.Count <> 1) or (outs[0] <> Src) then
    begin
      Inc(Failed);
      WriteLn('FAIL ', What);
      WriteLn('  src  [', Src, ']');
      WriteLn('  outs [', StringReplace(Trim(outs.Text), sLineBreak, ' ~OR~ ',
                                        [rfReplaceAll]), ']');
    end;
  finally
    outs.Free;
  end;
end;

{ Convert, then render ONCE over an injected sequence of raw RNG values. The instrument
  for what an outcome set cannot show: whether a construct SPENT a draw. Every value the
  conversion needs comes back in MacroVars, so the render sees the same context a host
  would give it. }
procedure CheckSeq(const What, Src: string; const Seq: array of Integer; const Want: string);
var vars: TStrMap; unsup: TStringList; ctx: TSpContext; tmpl, got: string;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax(Src, vars, unsup);
    ctx := Default(TSpContext);
    ctx.PostProcess := False;
    ctx.Vars := vars;
    ctx.Rng := TSequenceRng.Create(Seq);
    try got := SpRender(tmpl, ctx); finally ctx.Rng.Free; end;
    Check(What, got, Want);
  finally
    vars.Free; unsup.Free;
  end;
end;

{ Convert, render many times, and assert the set of outputs is exactly the two given --
  for a block that must still be a spin after the conversion. }
procedure CheckSpins(const What, Src, A, B: string);
var outs: TStringList;
begin
  outs := TStringList.Create;
  try
    Outcomes(Src, 600, False, outs);
    Inc(Checks);
    if (outs.Count <> 2) or (outs.IndexOf(A) < 0) or (outs.IndexOf(B) < 0) then
    begin
      Inc(Failed);
      WriteLn('FAIL ', What);
      WriteLn('  src  [', Src, ']');
      WriteLn('  outs [', StringReplace(Trim(outs.Text), sLineBreak, ' ~OR~ ',
                                        [rfReplaceAll]), ']');
    end;
  finally
    outs.Free;
  end;
end;

{ Stronger than CheckVerbatim: asserts the converter did not touch the text AT ALL --
  same string out, nothing lifted into the variable map, nothing reported. CheckVerbatim
  alone cannot tell "left alone" from "lifted", because a lifted construct is designed to
  render verbatim; only the counts distinguish them. }
procedure CheckUntouched(const What, Src: string);
var vars: TStrMap; unsup: TStringList; got: string;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    got := SpGsaToSpintax(Src, vars, unsup);
    Inc(Checks);
    if (got <> Src) or (vars.Count <> 0) or (unsup.Count <> 0) then
    begin
      Inc(Failed);
      WriteLn('FAIL ', What);
      WriteLn('  got  [', got, ']  lifted=', vars.Count, ' refused=', unsup.Count);
    end;
  finally
    vars.Free; unsup.Free;
  end;
end;

{ ─── 1. bracketed macros survive the render ──────────────────────────────── }

procedure TestMacros;
var ctx: TSpContext; vars: TStrMap; unsup: TStringList; tmpl: string;
begin
  ctx := Default(TSpContext);
  ctx.PostProcess := False;

  { the defect this exists for: unconverted, the engine eats the brackets }
  Check('unconverted #file[] loses its brackets',
        SpRender('Comment: #file[C:\d\c.txt,1,S] end', ctx),
        'Comment: #fileC:\d\c.txt,1,S end');

  { every bracketed macro the guide documents, end to end }
  CheckVerbatim('macro/file',             'x #file[c.txt,1,S] y');
  CheckVerbatim('macro/file_links',       'x #file_links[names.dat,2,S] y');
  CheckVerbatim('macro/file_links-range', 'x #file_links[names.dat,[2..10],S] y');
  CheckVerbatim('macro/grabbedAll',       'x #grabbedAll[1,5] y');
  CheckVerbatim('macro/gennick',          'x #gennick[XYZ,3,9] y');
  CheckVerbatim('macro/random',           'x #random[0..9,A..Z] y');
  CheckVerbatim('macro/err',              'x #err[404] y');

  { the two shapes the engine would not merely truncate but SHUFFLE, because a `|` inside
    the brackets reads to it as a list of options }
  CheckVerbatim('macro/openai-with-pipe', 'x #openai[gpt,write a|b|c,50] y');
  CheckVerbatim('macro/percent-form-with-pipe',
                'x %related_url_link[ignore=domain1.com|url2.com]% y');

  { one entry per macro, value already neutralized, keyed under the chosen prefix }
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax('#file[a,1,S] and #file_links[b,2,L]', vars, unsup);
    Check('two macros become two references', tmpl, '%__gsa_m1% and %__gsa_m2%');
    CheckTrue('both macros are reported', vars.Count = 2);
    CheckTrue('the stored value is neutralized, not raw', Pos('[', vars['__gsa_m1']) = 0);
    Check('the stored value restores to the original',
          SpSafetyRestore(vars['__gsa_m2']), '#file_links[b,2,L]');
    CheckTrue('a macro is not an unsupported block', unsup.Count = 0);
  finally
    vars.Free; unsup.Free;
  end;

  { a host that ignores the map gets a visible placeholder, not a mangled macro }
  Check('an ignored macro map fails visibly',
        SpRender(Conv('x #file[a,1,S] y'), ctx), 'x %__gsa_m1% y');

  { the macros that already pass through must be left exactly alone }
  CheckVerbatim('macro/spinfile',       '%spinfile-C:\n.txt%');
  CheckVerbatim('macro/file-equals',    '#file=C:\n.txt');
  CheckVerbatim('macro/spin-nospin',    'a #spin b #nospin c');
  CheckVerbatim('macro/columnspinfile', '%columnspinfile-C:\a.txt-2%');
  CheckVerbatim('macro/random-dashes',  '%random-1-9%');
  CheckVerbatim('macro/trans-block',    '#trans_en_de hello #notrans');

  { an unbalanced bracket is not a macro; it survives anyway, because the literals pass
    protects a bare bracket whether or not a macro claimed it }
  CheckVerbatim('macro/unbalanced', '#file[oops');
end;

{ ─── 2. the tilde form is our permutation ────────────────────────────────── }

procedure TestTilde;
var outs: TStringList; i, n: Integer;
begin
  Check('tilde becomes a permutation', Conv('~{One.|Two.|Three.}'), '[One.|Two.|Three.]');
  Check('a plain block is not touched', Conv('{One.|Two.}'), '{One.|Two.}');
  Check('nested tilde converts too', Conv('~{a|~{b|c}}'), '[a|[b|c]]');
  CheckVerbatim('tilde/lone-tilde-is-text', 'cost ~ 5 dollars');

  outs := TStringList.Create;
  try
    { the guide: "all variations are used but in a random order" -- so every output is a
      permutation of all three, and all six orders are reachable }
    Outcomes('~{One.|Two.|Three.}', 4000, False, outs);
    CheckTrue('tilde reaches all six orderings of three options', outs.Count = 6);
    n := 0;
    for i := 0 to outs.Count - 1 do
      if (Pos('One.', outs[i]) > 0) and (Pos('Two.', outs[i]) > 0)
         and (Pos('Three.', outs[i]) > 0) then Inc(n);
    CheckTrue('every tilde output uses every option', n = outs.Count);
    { the guide's example joins them with a single space }
    CheckTrue('tilde joins with one space', outs.IndexOf('One. Three. Two.') >= 0);
  finally
    outs.Free;
  end;
end;

{ ─── 3. spintags, the guide's per-option form ────────────────────────────── }

procedure TestPerOptionTags;
var outs: TStringList; made: string;
begin
  made := Conv('{#TAG1 I love {the|your} site|#TAG2 Hello there}. ' +
               '{#TAG1 Best forum ever.|#TAG2 How are you?}');
  CheckTrue('a definition is emitted for the group', Pos('#def %__gsa_g1_1%', made) > 0);
  CheckTrue('no tag survives into the template', Pos('#TAG', made) = 0);

  outs := TStringList.Create;
  try
    Outcomes('{#TAG1 I love {the|your} site|#TAG2 Hello there}. ' +
             '{#TAG1 Best forum ever.|#TAG2 How are you?}', 3000, False, outs);
    { exactly the pairings the guide promises and NOTHING else -- the whole point is that
      "Hello there. Best forum ever." can never appear }
    Check('only the guide''s two pairings are reachable', outs.Text,
          'Hello there. How are you?' + sLineBreak +
          'I love the site. Best forum ever.' + sLineBreak +
          'I love your site. Best forum ever.' + sLineBreak);

    Outcomes('{#A 1a|#B 1b|#C 1c}-{#A 2a|#B 2b|#C 2c}-{#A 3a|#B 3b|#C 3c}',
             4000, False, outs);
    Check('three tags stay aligned across three blocks', outs.Text,
          '1a-2a-3a' + sLineBreak + '1b-2b-3b' + sLineBreak + '1c-2c-3c' + sLineBreak);

    Outcomes('{#A 1a|#B 1b}-{#B 2b|#A 2a}', 2000, False, outs);
    Check('a later block may list its tags in another order', outs.Text,
          '1a-2a' + sLineBreak + '1b-2b' + sLineBreak);

    Outcomes('{#A 1a|#B 1b}{#C 2c|#D 2d}', 4000, False, outs);
    Check('different tag sets are independent groups', outs.Text,
          '1a2c' + sLineBreak + '1a2d' + sLineBreak +
          '1b2c' + sLineBreak + '1b2d' + sLineBreak);

    Outcomes('{#A a|#B b|#C c|#D d}', 6000, False, outs);
    Check('four tags are all reachable', outs.Text,
          'a' + sLineBreak + 'b' + sLineBreak + 'c' + sLineBreak + 'd' + sLineBreak);

    { one block with tags is no correlation at all: it spins, tags removed }
    Outcomes('{#A a|#B b}', 2000, False, outs);
    Check('a single tagged block just spins', outs.Text,
          'a' + sLineBreak + 'b' + sLineBreak);
    CheckTrue('and needs no definition', Pos('#def', Conv('{#A a|#B b}')) = 0);
  finally
    outs.Free;
  end;
end;

{ ─── 4. the block form the request described, measured and refused ───────── }

{ The feature request described a tag on the whole BLOCK, with the chosen option's INDEX
  reused by every later block carrying the same tag. It was implemented that way, and then
  run in SER's own Article Manager: eight copies of a one-tag three-option block returned

      2 1 1 1 1 1 1 1

  where index correlation predicts eight identical digits with probability 1. So SER does
  not do this, and the conversion was removed rather than kept as a plausible guess. Seven
  of the eight gave `1`, the option the tag sits on, which points somewhere -- but not
  anywhere documented, so these blocks are refused and reported. }
procedure TestBlockFormRefused;
var outs: TStringList;
begin
  CheckVerbatim('blockform/two-options', '{#tag1 A|B} then {#tag1 C|D}');
  CheckVerbatim('blockform/three-options', '{#t 1|2|3}-{#t x|y|z}');
  Check('the request''s own example is reported, not translated',
        Refused('{#tag1 variation1|variation2|variation3} something else ' +
                '{#tag1 variation1|variation2|variation3}'),
        '{#tag1 variation1|variation2|variation3};' +
        '{#tag1 variation1|variation2|variation3};');

  { and a single such block is refused too -- there is no "harmless" case of a rule we
    have measured to be wrong }
  CheckVerbatim('blockform/single', '{#tag1 A|B}');

  outs := TStringList.Create;
  try
    { the shape actually run in SER, so the file records what was asked and what came back }
    Outcomes('{#tagA 1|2|3} {#tagA 1|2|3}', 500, False, outs);
    Check('the measured shape comes back verbatim', outs.Text,
          '{#tagA 1|2|3} {#tagA 1|2|3}' + sLineBreak);
  finally
    outs.Free;
  end;
end;

{ ─── 4a. ordinary GSA text that this engine would read as syntax ─────────── }

{ GSA has no permutation and no comment syntax, so a square bracket or a `/#` in a SER
  template is an ordinary character -- to SER. To this engine they are not, and every case
  below was a silent corruption before the literals pass: brackets eaten, bracketed text
  SHUFFLED where it held a pipe, and a fragment URL swallowing the rest of the document as
  an unterminated comment. BBCode and `#top` links are everyday article-template content. }
procedure TestLiteralText;
begin
  CheckVerbatim('literal/bbcode',        'Read [b]this[/b] now.');
  CheckVerbatim('literal/footnote',      'See note [1] and [2].');
  CheckVerbatim('literal/bracket-pipe',  'Price [10|20] USD.');
  CheckVerbatim('literal/fragment-url',  'Go to http://example.com/#top now.');
  CheckVerbatim('literal/comment-close', 'a #/ b');
  CheckVerbatim('literal/hash-bracket',  '#[a,b]');

  { a directive line is this engine's, not GSA's -- the whole line used to vanish }
  CheckVerbatim('literal/set-line',     '#set %x% = 1');
  CheckVerbatim('literal/def-line',     '#def %x% = 1');
  CheckVerbatim('literal/include-line', '#include "other"');
  { but a `#` that opens no directive of ours is left where it is }
  CheckUntouched('literal/non-directive-hash', '#trans hello #notrans');

  { A spin whose first option opens with a character this engine reserves must still spin,
    over the author's own text. Both inputs below genuinely need the escape: unconverted,
    the conditional block renders its else branch every time and the plural block renders
    its second option every time. A block opening with a question mark but carrying no
    second one would NOT belong here -- that is a malformed conditional, which already
    falls through to an enumeration, so it passes with or without the escape and would be
    a test that cannot fail. It was the first thing tried here, and the mutation run is
    what caught that it proved nothing. }
  CheckSpins('literal/conditional-block', '{?a?b|c}', '?a?b', 'c');
  CheckSpins('literal/plural-block', '{plural 2:one|two}', 'plural 2:one', 'two');

  { The escape must also be RNG-NEUTRAL -- it may not spend a draw, or every choice after
    it in the document shifts. CheckSpins above cannot see that: a construct that consumes
    a draw it should not still reaches all of its options, just under different seeds. So
    this one drives the converted template with an injected SEQUENCE and asserts what the
    block AFTER the escaped one gets. Codex review, 2026-09-12: the escape used to lift the
    first character into a variable, which spent nothing; the empty enumeration that
    replaced it did spend a draw until RenderEnumeration was taught the reference's
    min = max short-circuit (local_tests TestSingleOptionDraw). }
  CheckSeq('literal/escape-is-rng-neutral', '{?a?b|c} {x|y}', [0, 0, 1], '?a?b x');
  CheckSeq('literal/escape-is-rng-neutral-second-option', '{?a?b|c} {x|y}', [1, 0, 1], 'c x');
  CheckSeq('literal/plural-escape-is-rng-neutral', '{plural 2:one|two} {x|y}', [0, 0, 1],
           'plural 2:one x');

  { none of this is a refusal -- the template is fully translated }
  Check('protected literals are not reported as unsupported',
        Refused('[b]x[/b] /# {?a|b}'), '');
end;

{ ─── 5. what it refuses, and what refusing must mean ─────────────────────── }

procedure TestRefusals;
begin
  { THE defect this section exists for. Leaving a block in the template is not leaving it
    alone: the engine reads it as an ordinary spin and prints one branch, tag and all. }
  CheckVerbatim('refuse/domain-tags', '{#.de Hallo Fremder!|#.com Hello Stranger!}');
  Check('domain tags are reported', Refused('{#.de Hallo!|#.com Hello!}'),
        '{#.de Hallo!|#.com Hello!};');

  CheckVerbatim('refuse/repeated-tag', '{#A one|#A two}');
  Check('a repeated tag is reported', Refused('{#A one|#A two}'), '{#A one|#A two};');

  { A tag may not contain a line break. Blank is space and tab only, so an option written
    across two lines used to swallow the newline INTO the tag name -- which is a group key,
    and group keys round-trip through TStringList.Text, which re-split on it. Every branch
    then resolved to nothing: the block rendered as the empty string, and Unsupported was
    empty too. Silent deletion of the author's text, by the unit whose rule forbids it. }
  CheckVerbatim('refuse/tag-with-newline', '{#T1' + sLineBreak + 'A b|#T2' + sLineBreak + 'C d}');
  Check('a tag with a line break is reported',
        Refused('{#T1' + sLineBreak + 'A b|#T2 C}'),
        '{#T1' + sLineBreak + 'A b|#T2 C};');

  { tagged, but neither all options nor the first alone }
  CheckVerbatim('refuse/tag-not-on-first', '{one|#B two}');
  CheckVerbatim('refuse/partial-tags', '{#A one|#B two|three|#D four}');

  { a lifted block keeps the author's macros, not this unit's placeholders }
  CheckVerbatim('refuse/keeps-inner-macro', '{#.de #file[a,1,S]|#.com b}');
  Check('a lifted block is reported with its macro intact',
        Refused('{#.de #file[a,1,S]|#.com b}'), '{#.de #file[a,1,S]|#.com b};');

  { nothing refused means an empty list }
  Check('a fully translated template refuses nothing', Refused('{a|b} ~{c|d}'), '');

  { plain spintax passes through the CONVERTER byte for byte -- it still spins, so the
    render is not the thing to compare; ordinary prose survives both }
  Check('nested plain spin is untouched',
        Conv('{This {was|is} wonderful.|Thank{ you| you all|s}}'),
        '{This {was|is} wonderful.|Thank{ you| you all|s}}');
  CheckUntouched('plain/prose', 'Plain text, no macros.');
  Check('empty input', Conv(''), '');
end;

{ ─── 5b. the lifted names carry an order, and the container does not ─────── }

procedure TestLiftOrder;
var vars: TStrMap; unsup: TStringList; tmpl, src: string; i: Integer;
begin
  { A consumer reads the header, sees a dictionary and invents an order. spintax-studio
    sorted the names as TEXT and shipped `m1 m10 m11 m12 m2 ...` for weeks -- the reader's
    tenth list between their first and second (spintax-win#4). The order the names carry
    was real all along and simply unsaid; it is in the header now, so it is pinned here.

    What is promised: `<prefix><kind><N>`, N ascending PER KIND in lift order, which for
    each kind is source order. }
  vars := TStrMap.Create; unsup := TStringList.Create;
  try
    src := '';
    for i := 1 to 12 do
      src := src + 'l' + IntToStr(i) + ' #file[list' + IntToStr(i) + '.txt,1,S]'#10;
    tmpl := SpGsaToSpintax(src, vars, unsup);
    Check('the twelfth macro is numbered twelve, not sorted as text',
          tmpl, 'l1 %__gsa_m1%'#10'l2 %__gsa_m2%'#10'l3 %__gsa_m3%'#10'l4 %__gsa_m4%'#10 +
                'l5 %__gsa_m5%'#10'l6 %__gsa_m6%'#10'l7 %__gsa_m7%'#10'l8 %__gsa_m8%'#10 +
                'l9 %__gsa_m9%'#10'l10 %__gsa_m10%'#10'l11 %__gsa_m11%'#10 +
                'l12 %__gsa_m12%'#10);
    Check('and N follows the source, so m10 holds the tenth list',
          vars['__gsa_m10'], SpNeutralize('#file[list10.txt,1,S]'));
  finally vars.Free; unsup.Free; end;

  { ACROSS kinds the counters are independent, so no ordering of the NAMES recovers the
    document order -- which is why the header sends a host to the returned template for
    that. Alternating a macro with an unconvertible block lifts m1 u1 m2 u2 m3. }
  vars := TStrMap.Create; unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax('#file[a.txt,1,S]'#10'{#.de Hallo|#.com Hello}'#10 +
                           '#file[b.txt,1,S]'#10'{#.fr Bonjour|#.es Hola}'#10 +
                           '#file[c.txt,1,S]', vars, unsup);
    Check('the two kinds are numbered independently, and the TEMPLATE holds the real order',
          tmpl, '%__gsa_m1%'#10'%__gsa_u1%'#10'%__gsa_m2%'#10'%__gsa_u2%'#10'%__gsa_m3%');
  finally vars.Free; unsup.Free; end;
end;

{ ─── 5a. the lifter's key: case, sharing, overlapping tag sets ───────────── }

procedure TestCaseAndOverlap;
var vars: TStrMap; unsup: TStringList; tmpl: string; outs: TStringList;
begin
  { TStringList.IndexOf folds case, and the lifter keys on the author's own text. Two
    macros differing only in case shared one variable, so the second rendered as the
    first -- a file name silently replaced by another. Shipped in v0.4.0. }
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax('#file[A.txt,1,S] and #file[a.txt,1,S]', vars, unsup);
    Check('macros differing only in case get their own variable',
          tmpl, '%__gsa_m1% and %__gsa_m2%');
    CheckTrue('and both are stored', vars.Count = 2);
  finally
    vars.Free; unsup.Free;
  end;
  { AND THE OTHER DIRECTION OF THE SAME LOOKUP, which nothing pinned until the lifter's
    two parallel lists became a map: identical text shares ONE variable. That is what makes
    a template full of square brackets cost one variable rather than hundreds, and a key can
    be got wrong this way as easily as the other -- one that accidentally carried a position
    or an occurrence index would satisfy every case check above and still give each repeat
    its own variable. Both directions together are what specify the key. }
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    tmpl := SpGsaToSpintax('#file[a.txt,1,S] x #file[a.txt,1,S] y #file[a.txt,1,S]',
                           vars, unsup);
    Check('identical macros share one variable',
          tmpl, '%__gsa_m1% x %__gsa_m1% y %__gsa_m1%');
    CheckTrue('and only one is stored', vars.Count = 1);
  finally
    vars.Free; unsup.Free;
  end;

  CheckVerbatim('case/two-macros', '#file[A.txt,1,S] and #file[a.txt,1,S]');
  CheckVerbatim('case/three-macros',
                '#file[Ab.txt,1,S] and #file[aB.txt,1,S] and #file[zz.txt,1,S]');
  { the same key path carries refused blocks }
  CheckVerbatim('case/two-refused-blocks',
                '{#.de Hallo|#.com Hello} / {#.DE HALLO|#.COM HELLO}');

  { A tag set that partly overlaps another is undocumented: `#A` is shared, but the sets
    differ. Independence is an answer, and not one anybody measured, so both blocks are
    refused instead. }
  CheckVerbatim('overlap/partial-tag-sets', '{#A a|#B b}{#A c|#C d}');
  Check('partly overlapping tag sets are reported',
        Refused('{#A a|#B b}{#A c|#C d}'), '{#A a|#B b};{#A c|#C d};');

  outs := TStringList.Create;
  try
    { an identical set on both blocks is still converted, and still correlates }
    Outcomes('{#A a|#B b}{#A c|#B d}', 3000, False, outs);
    Check('an identical tag set still correlates', outs.Text,
          'ac' + sLineBreak + 'bd' + sLineBreak);
    { and two sets that share nothing are still independent }
    Outcomes('{#A a|#B b}{#C c|#D d}', 4000, False, outs);
    CheckTrue('disjoint tag sets stay independent', outs.Count = 4);
  finally
    outs.Free;
  end;
end;

{ ─── 5b. the cosmetic stage is this family's typography, not GSA's ───────── }

{ Reported from real use while porting the converter into an editor: a rescued macro comes
  back with a space inside it.

      #file[l.txt,1,S]   ->   #file[l.txt,1, S]

  It is NOT a defect here, and not the converter's. The family's pipeline runs the cosmetic
  post-process BEFORE the sentinel restore, so `neutralize` protects structural characters
  from the PARSER, never the text from the typography. The brackets survive because they
  are sentinels; the comma is an ordinary character, and step 7 puts a space after it when
  a letter follows. Measured against @spintax/core on 2026-08-06, which returns the same
  bytes for the same input, so this is the contract rather than a divergence.

  The symptom is wider than the comma, and that is the real point: with the cosmetic stage
  on, this engine also capitalises sentence starts and collapses spacing in the AUTHOR'S
  GSA text. A converted template is meant to be rendered and handed back to SER, whose
  typography is its own -- so render it with PostProcess=False. These assertions exist so
  that if the family ever exempts neutralized spans, this suite says so instead of
  silently changing what SER receives. }
procedure TestCosmeticStageIsOurs;
begin
  { the recommended setting: nothing is retypeset }
  CheckVerbatim('cosmetic/off-is-verbatim', 'a #file[l.txt,1,S] b');

  { and with it on -- pinned as the family's behaviour, not endorsed as desirable }
  Check('cosmetic/on-spaces-a-comma-in-a-macro',
        ConvRender('#file[l.txt,1,S]', True), '#file[l.txt,1, S]');
  Check('cosmetic/on-also-capitalises-the-author''s-text',
        ConvRender('a #file_links[names.dat,2,S] b', True),
        'A #file_links[names.dat,2, S] b');
  { a digit after the comma takes no space -- the shape of the rule, so a change is visible }
  Check('cosmetic/on-leaves-a-comma-before-a-digit',
        ConvRender('#err[404,1] x', True), '#err[404,1] x');
end;

{ ─── 6. the generated names cannot collide ───────────────────────────────── }

procedure TestNamespace;
var made, out1: string;
begin
  { a template that already mentions the default prefix must push it aside }
  made := Conv('%__gsa_m1% #file[x,1,S]');
  CheckTrue('a colliding reference moves the prefix', Pos('%__gsa2_m1%', made) > 0);
  CheckTrue('the author''s own name is left where it was', Pos('%__gsa_m1%', made) > 0);
  Check('a colliding reference still renders both apart',
        ConvRender('%__gsa_m1% #file[x,1,S]', False), '%__gsa_m1% #file[x,1,S]');

  { the engine folds variable case, so the check has to fold it too }
  Check('a collision in another case also moves the prefix',
        ConvRender('%__GSA_M1% #file[x,1,S]', False), '%__GSA_M1% #file[x,1,S]');

  { A line that looks like one of this engine's directives is ordinary text in a GSA
    template, so it must come out as written rather than being consumed -- and its name
    must not collide with the generated ones either. }
  out1 := Trim(ConvRender('#def %__gsa_g1_1% = zz' + sLineBreak +
                          'x {#A a|#B b}{#A c|#B d}', False));
  CheckTrue('an author directive line stays literal text',
            Pos('#def %__gsa_g1_1% = zz', out1) = 1);
  CheckTrue('and the correlated pair still holds',
            (Pos('x ac', out1) > 0) or (Pos('x bd', out1) > 0));
end;

{ ─── 7. the documented artifact ──────────────────────────────────────────── }

procedure TestArtifacts;
var made: string;
begin
  made := Conv('{#A a|#B b}{#A c|#B d} tail');
  CheckTrue('definitions come after the body', Pos('#def', made) > Pos('tail', made));
  Check('post-process trims the blank lines a definition leaves',
        ConvRender('{#A one|#B one} {#A only|#B only}', True), 'One only');
end;

{ ─── 8. the features together ────────────────────────────────────────────── }

procedure TestCombined;
var outs: TStringList;
begin
  outs := TStringList.Create;
  try
    Outcomes('{#T1 Great|#T2 Poor} service. #file_links[c.txt,2,S] ~{A.|B.} ' +
             '{#T1 Recommended.|#T2 Avoid.}', 4000, False, outs);
    Check('tags, macro and tilde coexist', outs.Text,
          'Great service. #file_links[c.txt,2,S] A. B. Recommended.' + sLineBreak +
          'Great service. #file_links[c.txt,2,S] B. A. Recommended.' + sLineBreak +
          'Poor service. #file_links[c.txt,2,S] A. B. Avoid.' + sLineBreak +
          'Poor service. #file_links[c.txt,2,S] B. A. Avoid.' + sLineBreak);
  finally
    outs.Free;
  end;

  CheckTrue('a tagged block nested in a tilde form converts',
            Pos('#TAG', Conv('~{x|{#TAG1 a|#TAG2 b}}')) = 0);
end;

{ How many variables and refusals one conversion produced, as `vars/refused`. }
function Lifted(const Src: string): string;
var vars: TStrMap; unsup: TStringList;
begin
  vars := TStrMap.Create;
  unsup := TStringList.Create;
  try
    SpGsaToSpintax(Src, vars, unsup);
    Result := IntToStr(vars.Count) + '/' + IntToStr(unsup.Count);
  finally
    vars.Free; unsup.Free;
  end;
end;

{ `/! … !/` (@spintax/core 0.14.0). The engine keeps a span's content as written, parser and
  post-process alike, and an author reaches for it to carry a SER macro through -- the 0.14.0
  changelog's own example. This unit used to process span content like any other text: the
  macro was lifted, its `%…m1%` reference landed INSIDE the span, where a reference is text,
  and the render printed the variable's name: `Pull from %__gsa_m1% here`. Measured on the
  unit before this section existed, 8 of these 17 checks fail -- the macro, the BBCode, the
  tagged option split on a span's `|`; the other 9 are guards that already held (a span in a
  lifted macro, a refused block, the scan's edge cases, a forged marker) and must keep
  holding. }
procedure TestVerbatimSpans;
var outs: TStringList; forged: string;
begin
  { the changelog example, both post-process settings: nothing lifted, the macro byte for
    byte -- the post-process would otherwise write `D: \kw.txt,1, S` }
  Check('span: changelog macro, post-process on',
        ConvRender('Pull from /!#file[D:\kw.txt,1,S]!/ here', True),
        'Pull from #file[D:\kw.txt,1,S] here');
  Check('span: changelog macro, post-process off',
        ConvRender('Pull from /!#file[D:\kw.txt,1,S]!/ here', False),
        'Pull from #file[D:\kw.txt,1,S] here');
  Check('span: nothing lifted from it', Lifted('Pull from /!#file[D:\kw.txt,1,S]!/ here'), '0/0');
  Check('span: the template keeps it as written',
        Conv('Pull from /!#file[D:\kw.txt,1,S]!/ here'), 'Pull from /!#file[D:\kw.txt,1,S]!/ here');

  { the same macro outside a span is still lifted, and still renders }
  Check('span: the macro outside is still lifted',
        Lifted('#file[D:\kw.txt,1,S] and /!#file[D:\kw.txt,1,S]!/'), '1/0');
  Check('span: both render the macro',
        ConvRender('#file[D:\kw.txt,1,S] and /!#file[D:\kw.txt,1,S]!/', False),
        '#file[D:\kw.txt,1,S] and #file[D:\kw.txt,1,S]');

  { no key from span content: brackets, a tagged block, a %…[…]% macro, a `/#` }
  Check('span: BBCode, tags and a percent macro inside lift nothing',
        Lifted('/![b]x[/b] {#T1 a|#T2 b} %related_url_link[ignore=a.com|b.com]% /# c #/!/'), '0/0');
  Check('span: ... and come out as written',
        ConvRender('/![b]x[/b] {#T1 a|#T2 b} %related_url_link[ignore=a.com|b.com]% /# c #/!/', True),
        '[b]x[/b] {#T1 a|#T2 b} %related_url_link[ignore=a.com|b.com]% /# c #/');

  { a span inside a converted construct is one opaque piece: its `|` splits nothing }
  outs := TStringList.Create;
  try
    Outcomes('{#T1 /!a|b!/ x|#T2 y} {#T1 1|#T2 2}', 400, False, outs);
    Check('span: inside a tagged option', outs.Text,
          'a|b x 1' + sLineBreak + 'y 2' + sLineBreak);
    Outcomes('~{/!a|b!/|c}', 400, False, outs);
    Check('span: inside a tilde form', outs.Text, 'a|b c' + sLineBreak + 'c a|b' + sLineBreak);
  finally
    outs.Free;
  end;

  { a span INSIDE a lifted macro is part of the macro's text: the lifted value is data, so the
    span prints with its delimiters, as SER would print those characters. With the documented
    PostProcess=False -- the cosmetic stage rewrites any lifted macro, span or not. }
  Check('span: inside a lifted macro, printed as written',
        ConvRender('#file[/!a|b!/,1,S] x', False), '#file[/!a|b!/,1,S] x');

  { a block this unit refuses is handed back as the author wrote it, span included: in the
    report, and in the default render, where the lifted value is data and the span is printed
    with its delimiters rather than parsed }
  Check('span: inside a refused block, reported as written',
        Refused('{#.de /!{x}!/ Hallo|#.com Hello}'), '{#.de /!{x}!/ Hallo|#.com Hello};');
  Check('span: inside a refused block, rendered as written',
        ConvRender('{#.de /!{x}!/ Hallo|#.com Hello}', False), '{#.de /!{x}!/ Hallo|#.com Hello}');

  { the engine's scan: the first `!/` after the opener closes, `/!/` is no span, an unclosed
    opener is text and the rest is converted as before }
  Check('span: /!/x!/ is the span /x', ConvRender('a /!/x!/ b', False), 'a /x b');
  Check('span: unclosed opener is text', ConvRender('a /! b [c]', False), 'a /! b [c]');
  Check('span: unclosed opener lifts the rest as before', Lifted('a /! b [c]'), '2/0');

  { a marker this unit did not write cannot be forged: the span range is stripped from the
    author's text outside spans, as the engine strips it }
  forged := SpCodePointToStr($F0000) + SpCodePointToStr($F1000) + SpCodePointToStr($F1000)
    + SpCodePointToStr($F0001);
  Check('span: a forged marker is stripped', ConvRender('a' + forged + 'b /!z!/', False), 'ab z');
end;

begin
  DefaultSystemCodePage := CP_UTF8;

  TestMacros;
  TestTilde;
  TestPerOptionTags;
  TestBlockFormRefused;
  TestLiteralText;
  TestRefusals;
  TestCosmeticStageIsOurs;
  TestCaseAndOverlap;
  TestLiftOrder;
  TestNamespace;
  TestArtifacts;
  TestCombined;
  TestVerbatimSpans;

  WriteLn(Format('gsa tests: %d checks, %d failed', [Checks, Failed]));
  if Failed > 0 then Halt(1);
end.
