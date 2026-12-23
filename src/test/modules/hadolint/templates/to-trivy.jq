def sev: if . == "error" then "HIGH"
         elif . == "warning" then "MEDIUM"
         else "LOW" end;
def wiki: if startswith("SC") then "https://www.shellcheck.net/wiki/\(.)"
          else "https://github.com/hadolint/hadolint/wiki/\(.)" end;
if type != "array" then
  error("Expected a Hadolint JSON array")
elif any(.[]; (.code | type) != "string" or (.message | type) != "string"
              or (.level | type) != "string" or (.line | type) != "number") then
  error("Invalid Hadolint finding")
else . end |
{
  SchemaVersion: 2,
  ArtifactName: $target,
  ArtifactType: "filesystem",
  Results: [{
    Target: $target,
    Class: "config",
    Type: "dockerfile",
    Misconfigurations: [ .[] | {
      ID: .code,
      Title: .message,
      Description: .message,
      Message: "ligne \(.line)",
      PrimaryURL: (.code | wiki),
      Severity: (.level | sev),
      Status: "FAIL"
    }]
  }]
}