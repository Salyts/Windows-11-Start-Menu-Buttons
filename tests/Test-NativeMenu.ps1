param(
    [string]$Source = (Join-Path $PSScriptRoot '..\windows-11-start-menu-buttons.wh.cpp'),
    [string]$Compiler = (Join-Path $env:ProgramFiles 'Windhawk\Compiler\bin\clang++.exe')
)
$ErrorActionPreference = 'Stop'
$sourceText = [IO.File]::ReadAllText((Resolve-Path $Source))
function Get-Section([string]$Start, [string]$End) {
    $a = $sourceText.IndexOf($Start)
    if ($a -lt 0) { throw "Missing section: $Start" }
    $b = $sourceText.IndexOf($End, $a)
    if ($b -lt $a) { throw "Missing section end: $End" }
    $sourceText.Substring($a, $b - $a)
}
$prefix = @'
#include <windows.h>
#include <shlwapi.h>
#include <string>
#include <vector>
#include <unordered_map>
#include <algorithm>
#include <iostream>
#include <cwctype>
#include <initializer_list>
static std::wstring Trim(std::wstring s) { while (!s.empty() && iswspace(s.front())) s.erase(s.begin()); while (!s.empty() && iswspace(s.back())) s.pop_back(); return s; }
static std::wstring ToLower(std::wstring s) { for(auto& c:s) c=towlower(c); return s; }
static bool StartsWithCI(const std::wstring& s,const std::wstring& p){return s.size()>=p.size()&&_wcsnicmp(s.c_str(),p.c_str(),p.size())==0;}
struct NativeAppEntry { std::wstring name, parsing; };

'@
$suffix = @'
static int tests=0;
#define CHECK(x) do { ++tests; if (!(x)) { std::cerr<<"FAIL line "<<__LINE__<<": "<<#x<<"\n"; return 1; } } while(0)
static NativeMenuState fixture() {
    NativeMenuState s;
    s.apps={{L"AnyDesk",L"A"},{L"Dell Optimizer",L"Dell"},{L"Excel",L"Microsoft.Office.Excel"},
        {L"Outlook",L"Microsoft.Office.Outlook"},{L"Outlook (classic)",L"Microsoft.Office.Classic"},
        {L"Python 3.12 Manuals (64-bit)",L"Manual"},{L"Word",L"Microsoft.Office.Word"},
        {L"Word",L"Microsoft.Office.Word"},{L"Word",L"Distinct"},{L"Word (2)",L"Another"}};
    return s;
}
int main(){
    auto s=fixture(); BuildNativeMenu(s);
    CHECK(s.visible.size()==9);
    CHECK(s.groups[L"Microsoft Office"].size()==5);
    CHECK(s.groups[L"Dell & hardware"].size()==1);
    CHECK(s.groups[L"Other shortcuts"].size()==1);
    auto rows=NativeRows(s); CHECK(rows.back().group==L"Other shortcuts");
    s.currentGroup=L"Microsoft Office"; rows=NativeRows(s);
    CHECK(rows[0].kind==NativeRowKind::Back); CHECK(rows.size()==6);
    s.query=L"outLOOK"; rows=NativeRows(s); CHECK(rows.size()==2);
    CHECK(rows[0].kind==NativeRowKind::App);
    s.query=L"no-match"; rows=NativeRows(s); CHECK(rows.size()==1&&rows[0].kind==NativeRowKind::Empty);
    s.query=L"word"; rows=NativeRows(s); CHECK(rows.size()==3);
    CHECK(rows[0].label!=rows[1].label&&rows[1].label!=rows[2].label&&rows[0].label!=rows[2].label);
    auto flat=fixture(); flat.options.flat=true; BuildNativeMenu(flat); CHECK(flat.groups.empty()); CHECK(flat.standalone.size()==9);
    auto custom=fixture(); custom.options.customGroups={{L"Productivity",L"group:Microsoft Office"},{L"Remote",L"Any*"}}; BuildNativeMenu(custom);
    CHECK(custom.groups[L"Productivity"].size()==5); CHECK(custom.groups[L"Remote"].size()==1); CHECK(!custom.groups.count(L"Microsoft Office"));
    auto hide=fixture(); hide.options.excluded=L"Dell*;id:Microsoft.Office.Classic"; hide.options.secondary=L"hide"; BuildNativeMenu(hide);
    CHECK(hide.visible.size()==6); CHECK(!hide.groups.count(L"Dell & hardware")); CHECK(!hide.groups.count(L"Other shortcuts"));
    auto inlineMode=fixture(); inlineMode.options.secondary=L"inline"; BuildNativeMenu(inlineMode); CHECK(!inlineMode.groups.count(L"Other shortcuts"));
    auto duplicates=fixture(); duplicates.options.keepDuplicates=true; BuildNativeMenu(duplicates); CHECK(duplicates.visible.size()==10);
    auto precedence=fixture(); precedence.options.customGroups={{L"First",L"Word*"},{L"Second",L"group:Microsoft Office"}}; BuildNativeMenu(precedence);
    CHECK(precedence.groups[L"First"].size()==3); CHECK(precedence.groups[L"Second"].size()==3);
    auto empty=fixture(); empty.options.excluded=L"*"; BuildNativeMenu(empty); rows=NativeRows(empty); CHECK(rows.size()==1&&rows[0].kind==NativeRowKind::Empty);
    std::cout<<tests<<" assertions passed\n";
}
'@
$model = (Get-Section 'enum class NativeRowKind' 'static std::wstring NativeReadSetting') +
         (Get-Section 'static bool NativePatternMatches' 'static void RenderNativeMenu')
$dir = Join-Path ([IO.Path]::GetTempPath()) ('windhawk-native-menu-test-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $dir | Out-Null
$cpp = Join-Path $dir 'test.cpp'
$exe = Join-Path $dir 'test.exe'
try {
    [IO.File]::WriteAllText($cpp, $prefix + "`n" + $model + "`n" + $suffix)
    & $Compiler '-std=c++23' '-static' '-target' 'x86_64-w64-mingw32' $cpp '-lshlwapi' '-o' $exe
    if ($LASTEXITCODE -ne 0) { throw 'Native menu model compilation failed' }
    & $exe
    if ($LASTEXITCODE -ne 0) { throw 'Native menu model tests failed' }
} finally {
    Remove-Item -LiteralPath $cpp,$exe -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $dir -ErrorAction SilentlyContinue
}