# Monthly vulnerability scan

`.github/workflows/security-scan.yml` runs on the 3rd of every month (and from Actions → «security scan» → Run workflow).

- **What:** OWASP ZAP baseline scan of the website, the system and the admin site. It is passive: it crawls the pages and reads the responses (headers, cookies, scripts) and sends no attacks. It is not a penetration test.
- **Log:** the Actions logs are public, so the log prints counts by risk only (High, Medium, Low, Informational). A High finding turns the run red.
- **Report:** the full report is encrypted with the backup passphrase (`BACKUP_PASSPHRASE`) and kept 30 days as the artifact `waad-security-scan`.

Read the report on your computer:

```
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -in zap-YYYY-MM-DD.tar.gz.enc -out zap.tar.gz   # asks for the passphrase
tar xzf zap.tar.gz
```

Each `zap/*.json` lists the findings. Many Low or Informational findings on GitHub Pages come from headers GitHub sets and Waad cannot change (they move to our control with the own domain). Record what was fixed or accepted in `the incident plan kept by the owner` → «Vulnerability log».
