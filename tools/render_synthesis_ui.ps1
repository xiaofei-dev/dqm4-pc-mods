#requires -Version 7.0
# Local reader for the Markdown source. Output stays beside docs/ under build/.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'docs/synthesis-ui-ux.md'
$target = Join-Path $root 'build/Synthesis-UI-UX.html'
$body = (ConvertFrom-Markdown -LiteralPath $source).Html
$menu = [regex]::Match($body,'(?m)^<p>(<a href="#01-.*)</p>')
if (-not $menu.Success) { throw 'Missing specification contents' }
$body = $body.Replace($menu.Value,'')
# Keep section links stable when the Markdown renderer changes its heading IDs.
$links = [regex]::Matches($menu.Groups[1].Value,'<a href="#(\d+)-[^"]+">([^<]+)</a>')
$nav = foreach ($link in $links) {
    $id = $link.Groups[1].Value
    $name = $link.Groups[2].Value
    $pattern = '<h2 id="[^"]+">' + [regex]::Escape($name) + '</h2>'
    if ($body -notmatch $pattern) { throw "Missing section $name" }
    $body = $body -replace $pattern, ('<h2 id="s'+$id+'">'+$name+'</h2>')
    '<a href="#s'+$id+'">'+$name+'</a>'
}
if ($links.Count -ne [regex]::Matches($body,'<h2 ').Count) { throw 'Outdated contents' }
$body = $body -replace 'href="(?!#|[a-z]+:|\.\./)','href="../docs/'
$body = $body -replace '<td>(#[A-F0-9]{6})</td>','<td><i style="background:$1"></i>$1</td>'
$body = $body.Replace('<table>','<div class="table"><table>').Replace('</table>','</table></div>')
$body = $body -replace '<li class="task-list-item"><input [^>]+/>(.*?)</li>','<li class="check"><label><input type="checkbox"><span>$1</span></label></li>'
$demo = @'
<fieldset>
<legend>Monsterpedia layout preview</legend>
<input type="radio" name="view" id="picked" checked><label for="picked">Selected</label>
<input type="radio" name="view" id="free"><label for="free">Unselected</label>
<input type="radio" name="view" id="got"><label for="got">Collected</label>
<div class="sample">
 <div class="row"><b>26</b><div>Monster name<small><span class="p">≈ 2 crosses · Train</span><span class="f">Nature</span><span class="g">Nature · 1 owned</span></small></div></div>
 <div class="detail"><b>42</b><div>Monster name<small><span class="p">About 2 crosses left</span><span class="f">See requirements</span><span class="g">Registered</span></small></div></div>
</div>
<div class="actions"><span class="lock">Preview pair</span><span class="tree">Plan tree</span><span class="goal"><span class="p">Remove goal</span><span class="f">Add goal</span><span class="g">Collected</span></span><span>Scan paddock</span></div>
</fieldset>
'@
$body = $body.Replace('<h2 id="s06">06 Monsterpedia and reserves</h2>','<h2 id="s06">06 Monsterpedia and reserves</h2>' + $demo)
$template = @'
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Synthesis Assist UI and UX specification</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#f5f7fa;color:#1d3148;font:16px/1.8 system-ui,sans-serif}
a{color:#086c75;text-underline-offset:4px}
nav{position:fixed;inset:0 auto 0 0;width:15rem;overflow:auto;padding:2rem 1rem;background:#111f31;color:#fff}
nav strong,nav a{display:block;padding:.43rem 1rem;border-radius:.4rem}
nav strong{font-size:1.18rem;color:#ffdb8b;margin-bottom:1rem}
nav a{color:#d5e6fc;font-size:.92rem;text-decoration:none}
nav a:hover,nav a:focus-visible{background:#165163;color:#fff}
main{margin-left:15rem;padding:2rem clamp(1rem,4vw,5rem) 6rem;max-width:86rem}
h1,h2,h3{line-height:1.4;color:#112742}
h1{font-size:clamp(1.65rem,3vw,2.65rem);letter-spacing:.02em}
h2{margin:2.7rem 0 1rem;padding-top:1rem;border-top:1px solid #cbd8e2;scroll-margin-top:.4rem}
h2:target{color:#0d7472}
h3{margin:1.7rem 0 .6rem;font-size:1.15rem}
li{margin:.35rem 0}p,li,td{overflow-wrap:anywhere}
code{font:.91em/1.6 Consolas,monospace;color:#0d626b;background:#e3eef1;border-radius:.3em;padding:.12em .28em}
pre{background:#112742;overflow:auto;border-radius:.7rem;padding:1.1rem}
pre code{background:none;color:#e6eef2;padding:0}
.table{margin:1rem 0 1.45rem;overflow:auto;background:#fff;border:1px solid #d6dfe8;border-radius:.75rem}
table{width:100%;font-size:.94rem;border-collapse:collapse;line-height:1.6}
th,td{padding:.65rem .85rem;text-align:left;vertical-align:top}
td{border-top:1px solid #e0e7ed;min-width:7rem}
th{color:#e9f9ff;background:#203c56;white-space:nowrap}
td:first-child{font-weight:600}tr:nth-child(even){background:#f8fafb}
i{display:inline-block;vertical-align:middle;width:1em;height:1em;border:1px solid #0003;border-radius:.28em;margin-right:.4em}
.check{list-style:none;margin-left:-1.8rem}
.check label{display:flex;align-items:baseline;gap:.6rem;cursor:pointer}
input{accent-color:#0d7472}
input:checked+span{text-decoration:line-through;color:#50746d}
fieldset{background:#132943;border-radius:14px;color:#f9fbfc;min-width:0;border:0;margin:2rem 0 1.3rem;padding:1rem}
legend{background:#203c56;color:#ffdb8b;padding:.2rem .75rem;border-radius:8px;font-size:.85rem}
fieldset label{cursor:pointer;padding:5px 8px;border-radius:5px;font-size:.9rem}
fieldset input:checked+label{background:#70e4e1;color:#082a39}
.sample{display:grid;grid-template-columns:2fr 3fr;gap:12px;margin:16px 0}
.sample>div{display:flex;align-items:center;padding:10px;gap:9px;border-radius:8px;line-height:1.4}
.sample b{display:grid;place-items:center;flex:none;color:#b6efea;background:#165163;border:1px solid #70e4e1;border-radius:6px;width:26px;height:26px;font-size:12px}
.row{border:1px solid #70e4e1;font-size:14px}
.detail{background:#fff9ed;color:#112742;font-size:17px}
.detail b{width:42px;height:42px}
.sample small{display:block;margin-top:3px;min-height:1.4em}
.actions{display:grid;grid-template-columns:repeat(4,1fr);gap:6px;font-size:.88rem;text-align:center}
.actions>span{border:1px solid #84a4b9;padding:.25rem 0;border-radius:.4rem}
.actions>span:last-child{background:#ffdb8b;color:#532e07;border-color:#ffdb8b}
fieldset .p,fieldset .f,fieldset .g{display:none}
#picked:checked~div .p,#free:checked~div .f,#got:checked~div .g{display:inline}
#free:checked~div .lock,#got:checked~div .lock,#got:checked~div .tree,#got:checked~div .goal{opacity:.58}
@media(max-width:880px){nav{position:static;width:auto;padding:1rem}nav strong{margin:0}nav a{display:inline-block;padding:.3rem .7rem}main{margin:0;padding:1rem}}
@media(max-width:560px){.sample{grid-template-columns:1fr}.actions{grid-template-columns:repeat(2,1fr)}fieldset label{padding:4px;font-size:.8rem}}
@media print{nav,fieldset{display:none}main{margin:0;padding:0}body{background:white;font-size:10pt}h2,h3{break-after:avoid}tr,pre{break-inside:avoid}table{font-size:9pt}td{min-width:0}.table,pre{overflow:visible}pre{white-space:pre-wrap}pre code,th{color:#112742}input:checked+span{text-decoration:none}}
</style></head>
<body><nav aria-label="Sections"><strong>Synthesis Assist UI and UX</strong>__NAV__</nav>
<main>__BODY__</main></body></html>
'@
$html = $template.Replace('__NAV__',($nav -join [Environment]::NewLine)).Replace('__BODY__',$body)
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
Set-Content -LiteralPath $target -Value $html -Encoding utf8NoBOM
Write-Output $target
