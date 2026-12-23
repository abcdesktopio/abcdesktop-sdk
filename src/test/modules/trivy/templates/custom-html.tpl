<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>Security Report</title>
  <style>
    :root { --bg:#f6f7f9; --card:#fff; --text:#1f2933; --muted:#6b7785; --border:#dde1e6;
            --crit:#b71c1c; --high:#e65100; --med:#f9a825; --low:#2e7d32; --unk:#757575; }
    @media (prefers-color-scheme: dark) {
      :root { --bg:#14181d; --card:#1d232a; --text:#e6e9ed; --muted:#9aa5b1; --border:#2d353e; }
    }
    body { font-family: system-ui, sans-serif; background:var(--bg); color:var(--text); margin:0; padding:24px; }
    h1 { margin:0 0 4px; }
    .meta { color:var(--muted); margin-bottom:20px; }
    .summary { display:flex; gap:12px; flex-wrap:wrap; margin-bottom:28px; }
    .badge { flex:1; min-width:120px; padding:14px; border-radius:8px; color:#fff; text-align:center; }
    .badge b { display:block; font-size:28px; }
    .badge.critical { background:var(--crit); } .badge.high { background:var(--high); }
    .badge.medium { background:var(--med); color:#222; } .badge.low { background:var(--low); }
    .badge.unknown { background:var(--unk); }
    section { background:var(--card); border:1px solid var(--border); border-radius:8px; padding:16px; margin-bottom:20px; }
    h2 { margin:0 0 4px; font-size:18px; word-break:break-all; }
    h3 { margin:16px 0 8px; font-size:15px; }
    .scroll { overflow-x:auto; }
    table { width:100%; border-collapse:collapse; font-size:14px; }
    th, td { text-align:left; padding:8px; border-bottom:1px solid var(--border); vertical-align:top; }
    th { color:var(--muted); font-weight:600; }
    .sev { font-weight:700; }
    .sev.critical { color:var(--crit); } .sev.high { color:var(--high); }
    .sev.medium { color:var(--med); } .sev.low { color:var(--low); } .sev.unknown { color:var(--unk); }
    a { color:#1976d2; } code { font-size:13px; }
    .ok { color:var(--low); }
    [hidden] { display:none !important; }
    .filters { display:flex; gap:10px; flex-wrap:wrap; align-items:center; background:var(--card);
               border:1px solid var(--border); border-radius:8px; padding:12px; margin-bottom:20px; }
    .filters label { display:inline-flex; align-items:center; gap:6px; padding:4px 10px; border-radius:6px;
                     color:#fff; font-weight:600; cursor:pointer; }
    .filters label.medium { color:#222; }
    .filters label.critical { background:var(--crit); } .filters label.high { background:var(--high); }
    .filters label.medium { background:var(--med); } .filters label.low { background:var(--low); }
    .filters label.unknown { background:var(--unk); }
    .filters button { font:inherit; padding:4px 10px; border:1px solid var(--border); border-radius:6px;
                      background:var(--card); color:var(--text); cursor:pointer; }
    .filters .visible-total { margin-left:auto; color:var(--muted); }
  </style>
</head>
<body>
  <!-- AUDIT_NAVIGATION -->
  {{- /* Count by severity */ -}}
  {{- $c := 0 }}{{- $h := 0 }}{{- $m := 0 }}{{- $l := 0 }}{{- $u := 0 }}
  {{- range . }}
    {{- range .Vulnerabilities }}
      {{- if eq .Severity "CRITICAL" }}{{ $c = add1 $c }}
      {{- else if eq .Severity "HIGH" }}{{ $h = add1 $h }}
      {{- else if eq .Severity "MEDIUM" }}{{ $m = add1 $m }}
      {{- else if eq .Severity "LOW" }}{{ $l = add1 $l }}
      {{- else }}{{ $u = add1 $u }}
      {{- end }}
    {{- end }}
    {{- range .Misconfigurations }}
      {{- if eq .Severity "CRITICAL" }}{{ $c = add1 $c }}
      {{- else if eq .Severity "HIGH" }}{{ $h = add1 $h }}
      {{- else if eq .Severity "MEDIUM" }}{{ $m = add1 $m }}
      {{- else if eq .Severity "LOW" }}{{ $l = add1 $l }}
      {{- else }}{{ $u = add1 $u }}
      {{- end }}
    {{- end }}
    {{- range .Secrets }}
      {{- if eq .Severity "CRITICAL" }}{{ $c = add1 $c }}
      {{- else if eq .Severity "HIGH" }}{{ $h = add1 $h }}
      {{- else if eq .Severity "MEDIUM" }}{{ $m = add1 $m }}
      {{- else if eq .Severity "LOW" }}{{ $l = add1 $l }}
      {{- else }}{{ $u = add1 $u }}
      {{- end }}
    {{- end }}
  {{- end }}

  <h1>Security Report</h1>
  <div class="meta">Generated on {{ now | date "02/01/2006 at 15:04" }}</div>

  <div class="summary">
    <div class="badge critical"><b id="count-critical">{{ $c }}</b>Critical</div>
    <div class="badge high"><b id="count-high">{{ $h }}</b>High</div>
    <div class="badge medium"><b id="count-medium">{{ $m }}</b>Medium</div>
    <div class="badge low"><b id="count-low">{{ $l }}</b>Low</div>
    <div class="badge unknown"><b id="count-unknown">{{ $u }}</b>Unknown</div>
  </div>

  <div class="filters">
    <label class="critical"><input type="checkbox" data-filter="critical" checked>Critical</label>
    <label class="high"><input type="checkbox" data-filter="high" checked>High</label>
    <label class="medium"><input type="checkbox" data-filter="medium" checked>Medium</label>
    <label class="low"><input type="checkbox" data-filter="low" checked>Low</label>
    <label class="unknown"><input type="checkbox" data-filter="unknown" checked>Unknown</label>
    <button type="button" id="filter-all">Tout</button>
    <button type="button" id="filter-none">Aucun</button>
    <span class="visible-total">Affichées : <span id="visible-total"></span></span>
  </div>

  {{- range . }}
  <section>
    <h2>{{ escapeXML .Target }}</h2>
    <div class="meta">Class: {{ .Class }}{{ if .Type }} · Type: {{ .Type }}{{ end }}</div>

    {{- if .Vulnerabilities }}
    <div class="group">
    <h3>Vulnerabilities (<span class="count">{{ len .Vulnerabilities }}</span>)</h3>
    <div class="scroll">
      <table>
        <tr><th>Severity</th><th>CVE</th><th>Package</th><th>Installed Version</th><th>Fixed Version</th><th>Title</th></tr>
        {{- range .Vulnerabilities }}
        <tr data-severity="{{ escapeXML .Severity }}">
          <td class="sev {{ lower .Severity }}">{{ .Severity }}</td>
          <td>{{ if .PrimaryURL }}<a href="{{ .PrimaryURL | escapeXML }}">{{ .VulnerabilityID }}</a>{{ else }}{{ .VulnerabilityID }}{{ end }}</td>
          <td><code>{{ escapeXML .PkgName }}</code></td>
          <td>{{ escapeXML .InstalledVersion }}</td>
          <td>{{ if .FixedVersion }}{{ escapeXML .FixedVersion }}{{ else }}—{{ end }}</td>
          <td>{{ escapeXML .Title }}</td>
        </tr>
        {{- end }}
      </table>
    </div>
    </div>
    {{- end }}

    {{- if .Misconfigurations }}
    <div class="group">
    <h3>Misconfigurations (<span class="count">{{ len .Misconfigurations }}</span>)</h3>
    <div class="scroll">
      <table>
        <tr><th>Severity</th><th>ID</th><th>Title</th><th>Message</th><th>Resolution</th></tr>
        {{- range .Misconfigurations }}
        <tr data-severity="{{ escapeXML .Severity }}">
          <td class="sev {{ lower .Severity }}">{{ .Severity }}</td>
          <td>{{ if .PrimaryURL }}<a href="{{ .PrimaryURL | escapeXML }}">{{ .ID }}</a>{{ else }}{{ .ID }}{{ end }}</td>
          <td>{{ escapeXML .Title }}</td>
          <td>{{ escapeXML .Message }}</td>
          <td>{{ if .Resolution }}{{ escapeXML .Resolution }}{{ else }}—{{ end }}</td>
        </tr>
        {{- end }}
      </table>
    </div>
    </div>
    {{- end }}

    {{- if .Secrets }}
    <div class="group">
    <h3>Secrets (<span class="count">{{ len .Secrets }}</span>)</h3>
    <div class="scroll"><table>
      <tr><th>Severity</th><th>Rule</th><th>Category</th><th>Lines</th><th>Content</th></tr>
      {{- range .Secrets }}
      <tr data-severity="{{ escapeXML .Severity }}">
        <td class="sev {{ lower .Severity }}">{{ .Severity }}</td>
        <td>{{ escapeXML .RuleID }}</td>
        <td>{{ printf "%s" .Category | escapeXML }}</td>
        <td>{{ .StartLine }}-{{ .EndLine }}</td>
        <td>Sensitive content hidden</td>
      </tr>
      {{- end }}
    </table></div>
    </div>
    {{- end }}

    {{- if and (not .Vulnerabilities) (not .Misconfigurations) (not .Secrets) }}
    <p class="ok">✔ No issues detected.</p>
    {{- end }}
  </section>
  {{- end }}
  <script>
    (function () {
      var boxes = document.querySelectorAll('input[data-filter]');
      var rows = document.querySelectorAll('tr[data-severity]');
      var groups = document.querySelectorAll('.group');
      var sections = document.querySelectorAll('section');
      var levels = ['critical', 'high', 'medium', 'low', 'unknown'];

      function bucket(severity) {
        var s = (severity || '').toLowerCase();
        return levels.indexOf(s) >= 0 ? s : 'unknown';
      }

      function apply() {
        var checked = {};
        boxes.forEach(function (box) { checked[box.dataset.filter] = box.checked; });
        var counts = {};
        levels.forEach(function (level) { counts[level] = 0; });
        var visibleTotal = 0;

        rows.forEach(function (row) {
          var level = bucket(row.dataset.severity);
          row.hidden = !checked[level];
          if (!row.hidden) { counts[level]++; visibleTotal++; }
        });
        groups.forEach(function (group) {
          var visible = group.querySelectorAll('tr[data-severity]:not([hidden])').length;
          group.hidden = visible === 0;
          group.querySelector('.count').textContent = visible;
        });
        sections.forEach(function (section) {
          var total = section.querySelectorAll('tr[data-severity]').length;
          var visible = section.querySelectorAll('tr[data-severity]:not([hidden])').length;
          section.hidden = total > 0 && visible === 0;
        });
        levels.forEach(function (level) {
          document.getElementById('count-' + level).textContent = counts[level];
        });
        document.getElementById('visible-total').textContent = visibleTotal + ' / ' + rows.length;
      }

      boxes.forEach(function (box) { box.addEventListener('change', apply); });
      document.getElementById('filter-all').addEventListener('click', function () {
        boxes.forEach(function (box) { box.checked = true; });
        apply();
      });
      document.getElementById('filter-none').addEventListener('click', function () {
        boxes.forEach(function (box) { box.checked = false; });
        apply();
      });
      apply();
    })();
  </script>
</body>
</html>