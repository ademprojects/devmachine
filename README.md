# devmachine

Ansible-Setup für eine RHEL-9.6-Entwicklermaschine mit:

- VS Code (Linux RPM aus `roles/app_vscode/files/`)
- VS Code Plugins (alle `*.vsix` aus `roles/app_vscode/files/plugins/` werden auto-discovered)
- IntelliJ IDEA (Linux tar.gz aus `roles/app_intellij/files/`, Plugins als `.zip`/`.jar` aus `roles/app_intellij/files/plugins/`)
- Google Chrome (RPM aus `roles/app_chrome/files/`)
- Postman (Tarball aus `roles/app_postman/files/`)
- XFCE-Desktop mit xrdp (RDP-Zugriff für `vm_owner[0]`)
- Podman (rootless für `vm_owner[0]`)
- pyenv + aktuelle Python-Version via Nexus für `vm_owner[0]`
- nvm + aktuelle Node-LTS via Nexus für `vm_owner[0]`
- OpenJDK 21 + 17 (`devel`-Pakete aus RHEL AppStream), 21 als System-Default
- Apache Maven via Nexus (systemweit) + `~vm_owner/.m2/settings.xml` mit Proxy- und Mirror-Config
- Git-Vorbereitung für `vm_owner[0]` (known_hosts, Identity, optionales Auto-Klonen unter `~/work/git`)
- Java-Entwicklungspaketen über ein Nexus-Repository
- Nexus-Konfiguration für `npm` und `pyenv`/`pip`
- Privoxy als lokaler Forwarding-Proxy (`127.0.0.1:8118` → interner bzw. externer Proxy je Domain)
- OpenVox-Agent (Puppet-kompatibel) + `jig`, RPMs aus `roles/app_openvox_agent/files/`
- Cronjobs per Inventory-Liste (`common_cron`)
- RPM-Build-Toolchain (`rpmbuild`, `rpmdevtools`, `rpmlint`, …) + `~/rpmbuild`-Baum (`app_rpmbuild`)

## Voraussetzungen

- Steuerrechner mit Ansible
- Zielsystem(e): RHEL 9.6
- Die Quell-Pakete liegen in den Rollen-Ordnern `roles/app_vscode/files/` (RPM, VSIX-Plugins
  unter `files/plugins/`),
  `roles/app_intellij/files/` (tar.gz, Plugins unter `files/plugins/`), `roles/app_chrome/files/` (Chrome-RPM)
  und `roles/app_postman/files/` (Postman-Tarball) — werden manuell
  dort hineinkopiert.
- EPEL-Pakete müssen via dnf installierbar sein. Die Rollen `common_xrdp` (XFCE + xrdp) und
  `app_cli` (mosh + ripgrep + fd-find) ziehen aus EPEL. Wenn dein Nexus EPEL nicht spiegelt,
  vorher den EPEL-Mirror als zusätzliches `yum_repository` einrichten (analog zum
  bestehenden `nexus-rhel9-baseos`).
- `vm_owner[0]` muss als Linux-User existieren und für xrdp-Login ein **Linux-Passwort**
  gesetzt haben. Das Playbook legt den User nicht an und setzt kein Passwort.
- Nur `ansible-core` nötig — keine zusätzlichen Galaxy-Collections.

## Linux-Pakete per PowerShell herunterladen

```powershell
pwsh -File ./tools/download-linux-ide-packages.ps1 -OutputDirectory ./downloads
```

Optional: direkt per SCP auf die Zielmaschine hochladen (initialer Login z. B. `root` mit Passwort):

```powershell
pwsh -File ./tools/download-linux-ide-packages.ps1 `
  -OutputDirectory ./downloads `
  -UploadToTarget `
  -ScpTargetHost rhel96.example.local `
  -ScpUsername root `
  -ScpTargetPath /opt/devmachine/packages
```

Optional (nur beim ersten Kontakt): `-ScpAcceptNewHostKey` setzen, damit neue Host-Keys automatisch akzeptiert werden.

Mit automatischer Passwortübergabe (wenn `sshpass` installiert ist):

```powershell
$pw = Read-Host "Root password" -AsSecureString
pwsh -File ./tools/download-linux-ide-packages.ps1 `
  -OutputDirectory ./downloads `
  -UploadToTarget `
  -ScpTargetHost rhel96.example.local `
  -ScpUsername root `
  -ScpPassword $pw
```

Hinweis: Für Produktion nach der Initialphase bevorzugt per SSH-Key und dediziertem User statt `root`+Passwort arbeiten.
Wenn `-ScpPassword` genutzt wird, nutzt `sshpass` intern die Umgebungsvariable `SSHPASS` während des Uploads.

Danach die Dateien in die jeweiligen Rollen-Ordner kopieren:

```bash
cp ./downloads/code-1.120.0-1778619100.el8.x86_64.rpm ./roles/app_vscode/files/
cp ./downloads/*.vsix                                 ./roles/app_vscode/files/plugins/
cp ./downloads/idea-2026.1.2.tar.gz                   ./roles/app_intellij/files/
cp ./downloads/intellij-plugins/*.zip                 ./roles/app_intellij/files/plugins/
```

Die Rollen `app_vscode` und `app_intellij` kopieren die Dateien dann auf den Zielhost und
installieren VS Code (systemweit, plus VSIX-Extensions für `vm_owner[0]`) bzw. IntelliJ
(unter `{{ vm_owner_home }}/apps/jetbrains/idea-*`, also `~/apps/jetbrains/idea-*`, mit Symlink
`/usr/local/bin/idea`).

## VS Code- und IntelliJ-Plugins per Skript holen

```bash
bash tools/download-ide-plugins.sh
```

Lädt die in der `VSCODE_EXTENSIONS`- und `INTELLIJ_PLUGINS`-Liste im Skript konfigurierten
Plugins per `curl` aus Marketplace bzw. JetBrains-Marketplace nach
`roles/app_vscode/files/plugins/` und `roles/app_intellij/files/plugins/`. Die Rollen
ziehen alle dort liegenden `*.vsix` bzw. `*.zip` automatisch (Auto-Discovery, keine
Plugin-Liste in Defaults pflegen).

## Standalone-Tools per Skript holen

```bash
bash tools/download-tools.sh
```

Lädt Postman, Nextcloud, KeePassXC, pyenv/CPython, nvm/Node, Go, Maven, das VS Code-RPM sowie die
RPMs für OpenVox-Agent und jig in die jeweiligen `roles/<rolle>/files/`. Pattern: das Skript holt
die Quelle, du committest die Datei (oder lässt sie .gitignored), die Rolle installiert
beim nächsten Playbook-Lauf.

### Versionen zentral pflegen (`versions.json`)

Alle gebündelten Versionen stehen **einmal** in `inventory/group_vars/all/versions.json`
(Variable `devmachine_versions`). Die Download-Skripte lesen die Datei über `tools/versions.sh`
(python3), Ansible lädt sie als `group_vars` für alle Hosts, und die Rollen-Defaults verweisen
darauf (z.B. `app_nvm_node_versions: "{{ devmachine_versions.node.versions }}"`).

| Schlüssel | Verwendet von |
|---|---|
| `python.versions` / `python.default` | `app_pyenv_python_versions` / `app_pyenv_python_default` |
| `node.versions` / `node.default` | `app_nvm_node_versions` / `app_nvm_node_default` |
| `maven.versions` / `maven.default` | `app_maven_versions` / `app_maven_default_version` |
| `openvox_agent` | `app_openvox_agent_version` |
| `jig` | Dateiname in `app_openvox_agent_extra_rpms` |
| `go`, `vscode`, `nextcloud`, `keepassxc`, `pyenv`, `nvm` | nur Download; die Rollen erkennen die Datei per Auto-Discovery |
| `intellij_build` | `tools/download-ide-plugins.sh` (kompatible Plugin-Versionen) |

`"latest"` heißt: neuestes Release zum Zeitpunkt des Downloads (bei `vscode` die aktuelle
Stable). Ablauf bei einem Versionswechsel: Wert in `versions.json` ändern →
`tools/download-tools.sh` laufen lassen → Playbook. Ein einmaliges Überschreiben per
Umgebungsvariable (`GO_VERSION=…`, `NODE_VERSIONS="…"` usw.) geht weiterhin, dann melden die
Rollen aber fehlende Dateien, solange `versions.json` nicht mitgezogen wird. Einzelne Hosts
können die Rollenvariablen (z.B. `app_nvm_node_default`) in `host_vars` überschreiben — die
Dateien müssen dafür gebündelt sein.

## Konfiguration

Standardwerte stehen in den jeweiligen `roles/<rolle>/defaults/main.yml` und können via `-e`
überschrieben werden, z. B.:

`app_workspace`-Rolle:

- `app_workspace_root` (Default `{{ vm_owner_home }}/work`, also `~/work`) — Verzeichnis für alle
  Projekte des Users.
- `app_workspace_link_name` (Default `work`) — Name des Symlinks im Home-Verzeichnis. Der Symlink
  wird nur angelegt, wenn `app_workspace_root` woanders als `~/<link_name>` liegt.
- Legt außerdem `~/apps` (Besitzer `vm_owner[0]`) an, unter dem alle App-Installs und
  Paket-Staging-Verzeichnisse liegen.

`common_sudo`-Rolle:

- `common_sudo_nopasswd` (Default `false`) — wenn `true`, passwordless sudo für `vm_owner[0]`
  in `/etc/sudoers.d/{{ vm_owner[0] }}`.

`app_vscode`-Rolle:

- `app_vscode_rpm` — Dateiname des VS Code RPMs in `files/`.
- `app_vscode_sha256` — optionale SHA256-Prüfung des RPMs.
- `app_vscode_package_dir` — Staging-Verzeichnis für das RPM auf dem Host (Default `{{ vm_owner_home }}/apps/packages`, also `~/apps/packages`).
- `app_vscode_plugins_subdir` — Unterverzeichnis unter `files/` für VSIX-Plugins (Default `plugins`).
  Alle `*.vsix` darin werden automatisch erkannt, auf den Host kopiert und für `vm_owner[0]`
  installiert. Drop-File → nächster Lauf zieht es hoch.

`app_intellij`-Rolle:

- `app_intellij_archive` — Dateiname des IntelliJ-Tarballs in `files/`.
- `app_intellij_sha256` — optionale SHA256-Prüfung des Tarballs.
- `app_intellij_install_dir` — Basis für die Extraktion (Default `{{ vm_owner_home }}/apps/jetbrains`, also `~/apps/jetbrains`).
- `app_intellij_symlink` — Symlink zum `idea`-Launcher.
- `app_intellij_package_dir` — Staging-Ort des Tarballs auf dem Host.
- `app_intellij_plugins_subdir` — Unterverzeichnis unter `files/` für Plugins (Default `plugins`).
  Alle `*.zip` darin werden in `<INSTALL>/plugins/` entpackt, alle `*.jar` direkt dort abgelegt.
  Drop-File → nächster Lauf zieht es hoch. **Achtung:** bei IntelliJ-Update wird das alte
  `idea-*`-Dir gewipt, Plugins werden im selben Lauf neu installiert.

`app_chrome`-Rolle:

- `app_chrome_rpm`
- `app_chrome_sha256`
- `app_chrome_package_dir`

`app_postman`-Rolle:

- `app_postman_package_dir` — Staging-Verzeichnis auf dem Host.
- `app_postman_install_dir` (Default `{{ vm_owner_home }}/apps/Postman`, also `~/apps/Postman`) — Zielverzeichnis nach Extraction.
- `app_postman_executable_name` (Default `Postman`) — Name des Launcher-Binarys im Install-Dir.
- `app_postman_symlink` (Default `/usr/local/bin/postman`).
- `app_postman_desktop_entry` / `app_postman_desktop_icon` — Pfad + Icon-Pfad
  für `/usr/share/applications/postman.desktop`. Icon-Default zeigt auf den Standard-Pfad
  innerhalb des Tarballs; bei abweichender Struktur per host_vars überschreiben.
- Tarball wird per Auto-Discovery aus `roles/app_postman/files/*.tar.gz` erkannt;
  genau ein Tarball muss vorhanden sein.

`app_git`-Rolle:

- `app_git_target_root` — Pflichtwurzel für alle Repo-Targets (Default `{{ vm_owner_home }}`).
- SSH-Keys: werden von `app_keyring` aus `user_data[*].ssh_keys` (oder den alten Einzelfeldern
  `ssh_keyfilename`/`ssh_pubkey`/`ssh_privkey`) deployed, via `common_vm_owner_facts` als
  `vm_owner_ssh_keys` exponiert. Private Keys werden passphrase-encrypted erwartet; hat kein Key
  einen `privkey`, wird auch das Clone-Autostart übersprungen.
- `app_git_user_name` / `app_git_user_email` — Git-Identity für `vm_owner[0]` (`git config --global`).
  Wenn leer, werden die Tasks übersprungen.
- `app_git_global_config` — Dict von zusätzlichen `git config --global`-Einträgen. Defaults:
  `init.defaultBranch=main`, `pull.rebase=false`, `fetch.prune=true`, `core.editor=vim`,
  `credential.helper=libsecret`.
- GitLab/GitHub-Zugriff ohne dass der Admin Geheimnisse kennt:
  - **SSH:** Der User erzeugt einen Key mit Passphrase (`ssh-keygen -t ed25519`), legt
    `ssh_pubkey` + verschlüsselten `ssh_privkey` in `user_data` ab und lädt den Public Key in
    GitLab hoch. gnome-keyring entsperrt den Key beim Login.
  - **HTTPS mit Personal Access Token:** Der Token kommt nicht ins Repo. Beim ersten HTTPS-
    `clone`/`push` gibt der User ihn einmal ein; `git-credential-libsecret` speichert ihn
    verschlüsselt in gnome-keyring (entsperrt mit dem Login-Passwort). Ohne entsperrten Keyring,
    z.B. in einer reinen SSH-Sitzung ohne Desktop, fragt git erneut nach dem Token.
- `app_git_packages` — installierte Pakete (Default `git`, `git-credential-libsecret`, `openssh-clients`).
- Host-Keys: kein vorab-Pinning. Das Clone-Script nutzt `StrictHostKeyChecking=accept-new`,
  d.h. neue Hosts werden beim ersten Clone in `~/.ssh/known_hosts` aufgenommen (TOFU);
  ab dem zweiten Clone gilt strikte Prüfung gegen den Erst-Eintrag.
- `app_git_repos` — Liste der zu klonenden Repos. Jeder Eintrag muss `repo` und `target` setzen,
  `target` muss unter `app_git_target_root` liegen. Beispiel:

  ```yaml
  app_git_repos:
    - repo: git@github.com:org/service-a.git
      target: /home/huhu/work/git/service-a
    - repo: git@github.com:org/service-b.git
      target: /home/huhu/work/git/service-b
  ```

  Die Clones laufen **nicht** während des Ansible-Runs, sondern beim ersten
  User-Login (XFCE-Session via xrdp). Die Rolle deployed `~/.local/bin/devmachine-clone-repos.sh`
  plus einen XDG-Autostart-Eintrag (`~/.config/autostart/devmachine-clone-repos.desktop`,
  von `xfce4-session` honoriert); beim Login lädt das Script den passphrase-encrypted Key via
  `ssh-add` in den gnome-keyring-Agent (`openssh-askpass`-GUI-Prompt), klont alle Repos und
  löscht Autostart + sich selbst, sobald jedes `target` ein Git-Working-Tree ist.
  Log: `~/.local/state/devmachine-clone-repos.log`. (`gnome-keyring` ist trotz Name
  DE-agnostisch und läuft unter XFCE genauso.)

  **IDE-Bootstrap.** Zusätzlich werden zwei Dateien aus `app_git_repos`
  abgeleitet (beide mit `force: false`, also nur Erstanlage — zum Refresh
  einfach die Datei löschen und Playbook erneut laufen lassen):
  - `~/work/devmachine.code-workspace` — VS-Code-Multi-Root-Workspace.
  - `~/.config/JetBrains/<IntelliJIdeaVersion>/options/recentProjects.xml` —
    füllt IntelliJs "Recent Projects". Die Version wird aus
    `app_intellij_home/product-info.json` (`dataDirectoryName`) ermittelt;
    keine manuelle Pflege nötig.

  **Projekt-Gruppierung.** Teilen sich mehrere Einträge denselben
  `dirname(target)`, wird dieser Parent als gemeinsamer Projekt-Root benutzt
  (Beispiel: `work/git/app1/backend` + `work/git/app1/frontend` → IDEs öffnen
  `work/git/app1` als Projekt mit `backend`/`frontend` als Subdirs). Standalone-Repos
  bleiben eigene Projekte. Override via optionalem `project:` Feld pro Repo.

`app_podman`-Rolle:

- `app_podman_packages`
- `app_podman_docker_compat`
- `app_podman_subuid_start`
- `app_podman_subuid_count`
- `app_podman_enable_lingering`
- `app_podman_verify_rootless`
- `app_podman_root_graphroot` — Container-Storage für root (Default `/var/lib/containers/storage`).
- `app_podman_user_graphroot` — rootless Container-Storage für `vm_owner[0]`
  (Default `{{ vm_owner_home }}/.local/share/containers/storage`).
  Root nutzt `<base>/root/storage`, `vm_owner[0]` nutzt `<base>/<user>/storage`.
- `app_podman_storage_driver` / `app_podman_storage_mount_program` — Overlay-Treiber-Konfiguration.
- `app_podman_harbor_host` — Hostname der Harbor-Instanz (z. B. `harbor.example.com`).
  Wenn gesetzt, wird der Host in `unqualified-search-registries` aufgenommen und ein
  `[[registry]]`-Block in `/etc/containers/registries.conf` erzeugt.
- `app_podman_unqualified_search_registries` — zusätzliche Suchregistries (werden hinter Harbor
  angehängt).
- `app_podman_auth_json` — Dict mit der `auth.json`-Struktur
  (`{auths: {"<registry>": {auth: "<base64-user:pass>"}}}`). Übergabe via host_vars
  (inline mit `!vault`-Block), `-e @secrets.yml --ask-vault-pass` oder direkt per
  `--extra-vars`. Wenn definiert, wird die Datei für root **und** `vm_owner[0]`
  unter `~/.config/containers/auth.json` deployed; sonst wird der Schritt geskippt.
  Keine Datei-Pfad-Konfiguration mehr — die Variable wird zur Laufzeit aufgelöst.

`app_pyenv`-Rolle:

- Pyenv-Tarball wird auf dem Controller per `tools/download-tools.sh` aus GitHub gezogen
  (`pyenv/pyenv` latest Release) und landet als `roles/app_pyenv/files/pyenv-<ver>.tar.gz`.
  Die Rolle macht Auto-Discovery per glob `pyenv-*.tar.gz` und failt klar wenn 0 oder >1 Files
  da sind (gleiches Pattern wie Postman/Nextcloud/KeePassXC).
- `app_pyenv_python_versions` — Liste der zu installierenden Python-Versionen
  (Default aus `versions.json`: `python.versions`). Jedes `Python-<ver>.tar.xz` muss in `files/` liegen
  (download-tools.sh holt das); die Rolle assertet das vor dem Build und legt die Tarballs
  in `${PYENV_ROOT}/cache/` ab, damit `pyenv install` keine Netzwerk-Fetches macht.
- `app_pyenv_python_default` — welche der Versionen `pyenv global` setzt (Default `python.default`).
- `app_pyenv_python_build_mirror_url` — `PYTHON_BUILD_MIRROR_URL` für `pyenv install`, wenn eine
  Version nicht im vorgeladenen Cache liegt (z.B. manuelles `pyenv install 3.13.3` auf der
  Maschine). Default `devmachine_pyenv_mirror_url` = `{{ nexus_url }}/pyenv-mirror/`, erwartet als
  **Nexus-Raw-Proxy auf `https://www.python.org/ftp/python/`**. Weg: Privoxy → interner Proxy.
- `app_pyenv_python_build_mirror_skip_checksum` (Default `true`) — setzt
  `PYTHON_BUILD_MIRROR_URL_SKIP_CHECKSUM=1`. Ohne das sucht python-build unter
  `<mirror>/<sha256>` (Layout von pyenvs eigenem Mirror), was ein Raw-Proxy auf python.org nicht
  liefert; mit dem Schalter wird `www.python.org/ftp/python` durch den Mirror ersetzt, also
  `<mirror>/3.14.5/Python-3.14.5.tar.xz`. Die SHA256-Prüfung des Downloads bleibt aktiv. Scheitert
  der Mirror, fällt python-build auf python.org zurück (über den Proxy).
- `app_pyenv_pip_index_url` — pip-Index für `~vm_owner/.pip/pip.conf` (Default = `devmachine_pip_index_url`).
- `app_pyenv_build_dependencies` — Pakete für `pyenv install` (gcc, make, *-devel).
- `app_pyenv_proxy_url` — HTTP/HTTPS-Proxy für den `pyenv install`-Lauf (Default = `proxy_url`).
- `app_pyenv_install_subdir` — Verzeichnisname unter `~vm_owner` (Default `.pyenv`).
- `app_pyenv_profile_path` — Pfad der erzeugten `/etc/profile.d/`-Datei.

`app_java`-Rolle:

- `app_java_packages` — Liste der zu installierenden OpenJDK-Pakete (Default
  `java-21-openjdk-devel` + `java-17-openjdk-devel`, beide aus RHEL 9.6 AppStream).
- `app_java_default_version` — Major-Version, die per `alternatives --set java/javac`
  als System-Default gesetzt wird (Default `21`).
- `app_java_profile_path` — `/etc/profile.d/`-Datei, die `JAVA_HOME` und `PATH` setzt.

`app_maven`-Rolle:

- `app_maven_versions` / `app_maven_default_version` — gebündelte Maven-Versionen und die aktive
  (Default aus `versions.json`: `maven.versions` / `maven.default`). Tarballs holt `download-tools.sh`.
- `app_maven_install_base` — Basis für die Extraktion (Default `~/apps/maven`, je Version ein Verzeichnis
  plus `current`-Symlink).
- `app_maven_symlink` — Symlink zum `mvn`-Launcher (Default `/usr/local/bin/mvn`).
- `app_maven_profile_path` — Pfad zum Profile-Snippet (setzt `M2_HOME`, `MAVEN_HOME`, `PATH`).
- `app_maven_nexus_repository` — URL des Maven-Repositories in Nexus (`<mirror>` in `settings.xml`).
- `app_maven_proxy_host` / `app_maven_proxy_port` — Proxy-Daten für die `<proxies>`-Sektion (Default lokaler Privoxy, `proxy_local_host`/`proxy_local_port`).
- `app_maven_non_proxy_hosts` — Pipe-getrennte Liste der vom Proxy ausgenommenen Hosts. Default:
  abgeleitet aus `common_nexus_no_proxy` (`.firma.intern` → `*.firma.intern`).

`app_nvm`-Rolle:

- nvm-Tarball + Node-Binaries werden auf dem Controller per `tools/download-tools.sh` aus
  GitHub bzw. nodejs.org gezogen und landen in `roles/app_nvm/files/` als `nvm-<ver>.tar.gz`
  und `node-<ver>-linux-x64.tar.xz`. Die Rolle macht Auto-Discovery
  per glob.
- `app_nvm_node_versions` — Liste der zu installierenden Node-Versionen
  (Default aus `versions.json`: `node.versions`). Jeder Eintrag muss als Binary in
  `files/` liegen.
- `app_nvm_node_default` — welche der Versionen `nvm alias default` setzt (Default `node.default`).
- `app_nvm_nodejs_mirror_url` — optionaler `NVM_NODEJS_ORG_MIRROR` für manuelles `nvm install`
  auf der Maschine (die Rolle selbst ruft `nvm install` nicht auf). Default leer = nvm-Default
  `nodejs.org` über den Proxy. Für Nexus z.B. `"{{ nexus_url }}/nodejs-dist"` (Raw-Proxy-Repo
  auf `https://nodejs.org/dist/`).
- `app_nvm_corepack_npm_registry_url` — `COREPACK_NPM_REGISTRY` in `/etc/profile.d/app-nvm.sh`,
  von dort lädt Corepack yarn/pnpm beim ersten Aufruf. Corepack liest `~/.npmrc` **nicht**, daher
  eigene Variable. Default = `app_nvm_npm_registry_url` ohne abschließenden `/` (Nexus `npm-group`,
  über Privoxy → interner Proxy); leer = `registry.npmjs.org`. Braucht Nexus für npm eine
  Anmeldung, muss der User zusätzlich `COREPACK_NPM_TOKEN` setzen.
- `app_nvm_set_default` — Default-Alias über `nvm alias default` setzen.
- `app_nvm_npm_registry_url` — npm-Registry für `~vm_owner/.npmrc` (Default = `devmachine_npm_registry_url`).
- `app_nvm_install_subdir`, `app_nvm_profile_path` — Verzeichnis und Profile-Snippet.

`app_privoxy`-Rolle:

- Installiert `privoxy` aus EPEL (wie `app_cli`; DNF muss EPEL bzw. einen Mirror auflösen).
- Schreibt `/etc/privoxy/config` komplett aus einem Template und prüft es vor dem Ersetzen mit
  `privoxy --config-test`. Die Action-/Filter-Dateien des RPMs bleiben unverändert.
- Läuft im Playbook direkt nach `common_packages`, damit alle späteren Rollen über
  `proxy_url` (= Privoxy) ins Netz kommen; Config-Änderungen werden sofort angewendet
  (`flush_handlers`).
- `app_privoxy_listen_address` (Default `{{ proxy_local_host }}:{{ proxy_local_port }}`). Andere
  Adressen brauchen zusätzlich einen Port in `common_dev_firewall_tcp_ports`.
- `app_privoxy_forward_proxy` (Default `{{ proxy_intern_host }}:{{ proxy_intern_port }}`) —
  `forward /`, Upstream für alle Requests ohne eigene Regel; leer = direkt.
- `app_privoxy_forward_rules` (Default `[]`) — Liste von `{pattern, proxy}` für einzelne Domains,
  z.B. `.jetbrains.com` über den externen Proxy; `proxy: "."` = direkt. Privoxy nimmt die
  **letzte** passende `forward`-Zeile; die Regeln stehen ganz am Ende und schlagen damit auch
  `app_privoxy_direct_domains` (z.B. `nexus.firma.intern` über den internen Proxy, während
  `.firma.intern` sonst direkt geht).
- `app_privoxy_direct_domains` (Default `[]`) — Domains am Upstream vorbei, z.B. `.firma.intern`.
  Loopback geht immer direkt.
- `app_privoxy_filtering_enabled` (Default `false`) — Werbe-/Tracker-Filter von Privoxy.
- `app_privoxy_extra_config` — rohe Zusatzzeilen am Ende der Config.

`app_openvox_agent`-Rolle:

- Installiert `openvox-agent-<version>.el9.x86_64.rpm` aus `roles/app_openvox_agent/files/`
  (per `tools/download-tools.sh` von `yum.voxpupuli.org`).
- `app_openvox_agent_version` (Default aus `versions.json`: `openvox_agent`).
- `app_openvox_agent_sha256` — optionales Checksum-Pinning.
- `app_openvox_agent_extra_rpms` — weitere RPMs aus `roles/app_openvox_agent/files/`, die mit dem
  Agent installiert werden (Liste von `{file, sha256}`). Default: `jig_<jig>_linux_amd64.rpm` mit
  `jig` aus `versions.json`. `download-tools.sh` holt jig aus den GitHub-Releases von
  `voxpupuli/jig` und prüft es gegen die `sha256sums.txt` des Releases.
- `app_openvox_agent_server` (Default `""`) — Puppet-Server. **Leer = Dienst `puppet` bleibt
  gestoppt und deaktiviert**, damit ein frischer Host keinen Cert-Request an einen unbekannten
  Server schickt.
- `app_openvox_agent_ca_server`, `app_openvox_agent_environment` (Default `production`),
  `app_openvox_agent_runinterval` (Default `30m`), `app_openvox_agent_certname` (leer = FQDN).
- `app_openvox_agent_extra_settings` — weitere `[agent]`-Optionen als Dict.
  Leere Werte entfernen die Option aus `puppet.conf`.

`app_rpmbuild`-Rolle:

- Installiert `app_rpmbuild_packages`: `rpm-build`, `rpmdevtools`, `rpmlint` (EPEL),
  `redhat-rpm-config`, `systemd-rpm-macros`, `createrepo_c`, `dnf-plugins-core`, `gcc`, `make`.
- Legt für `vm_owner[0]` den Build-Baum `app_rpmbuild_topdir` (Default `~/rpmbuild`) mit
  `BUILD`, `BUILDROOT`, `RPMS`, `SOURCES`, `SPECS`, `SRPMS` an und setzt `%_topdir` in
  `~/.rpmmacros`. Weitere Macros über `app_rpmbuild_macros` (Dict). Von Hand eingetragene
  Macros bleiben erhalten.
- `app_rpmbuild_mock_enabled` (Default `false`) — installiert `mock` (EPEL) und nimmt
  `vm_owner[0]` in die Gruppe `mock` auf. Die Chroot-Repos müssen über Proxy/Nexus erreichbar sein.

Typischer Ablauf:

```bash
cd ~/rpmbuild/SPECS
rpmdev-newspec foo          # Spec-Gerüst
spectool -g -R foo.spec     # Sources nach ~/rpmbuild/SOURCES (über Proxy)
sudo dnf builddep foo.spec  # BuildRequires installieren
rpmbuild -ba foo.spec       # RPM + SRPM nach ~/rpmbuild/{RPMS,SRPMS}
rpmlint ../RPMS/*/foo-*.rpm
```

`common_cron`-Rolle:

- Installiert `cronie`, aktiviert `crond` und verwaltet Jobs über `ansible.builtin.cron`.
- `common_cron_jobs` (Default `[]`) — Liste von Jobs mit `name` (Pflicht, eindeutig pro
  User/`cron_file`), `job`, `user` (Default `root`), `minute`/`hour`/`day`/`month`/`weekday`
  oder `special_time`, optional `cron_file` (`/etc/cron.d/`), `disabled`, `state`.
- `common_cron_env` — Variablen am Kopf einer Crontab (`MAILTO`, `PATH`, …).
- Ungültige Einträge (fehlender `name`/`job`, doppelte Namen, falsches `special_time`) brechen
  den Lauf vor jeder Änderung ab.

```yaml
common_cron_jobs:
  - name: podman image prune
    user: "{{ vm_owner_name }}"
    special_time: weekly
    job: podman image prune -af >/dev/null 2>&1
```

`common_nexus`-Rolle (Foundation — alle anderen Rollen referenzieren die Variablen):

- `devmachine_nexus_fqdn` / `devmachine_nexus_scheme` / `devmachine_nexus_repository_path` — Nexus-Endpoint.
- Drei Proxies, je `*_host` / `*_port`, daraus `proxy_intern_url`, `proxy_extern_url`,
  `proxy_local_url` (Schema `devmachine_proxy_scheme`, lokal immer `http`):

  | Proxy | Default | Wer nutzt ihn |
  |---|---|---|
  | `proxy_intern_*` | `intern.example.com:3128` | dnf (`dnf.conf`), podman (Pulls + Container-Env), SSH-ProxyCommand aus `app_keyring`, Privoxy `forward /` |
  | `proxy_extern_*` | `extern.example.com:3128` | nur über Privoxy-Regeln (`app_privoxy_forward_rules`, z.B. `.jetbrains.com`) |
  | `proxy_local_*` | `127.0.0.1:8118` (Privoxy) | `proxy_url`: `/etc/profile.d` (`HTTP(S)_PROXY`), VS Code, Maven, pyenv |

  dnf und podman gehen bewusst direkt zum internen Proxy: dnf installiert Privoxy erst, und
  in einem Container zeigt `127.0.0.1` auf den Container selbst.

  **Nexus nur über den internen Proxy erreichbar** (Beispiel in `group_vars/devmachines`):
  Nexus darf dann nicht in `common_nexus_no_proxy` stehen — auch nicht über eine Domain wie
  `.firma.intern`, denn eine einzelne Subdomain lässt sich in `NO_PROXY` nicht ausnehmen. Andere
  interne Hosts gehen stattdessen über `app_privoxy_direct_domains` direkt, und eine Regel
  `{pattern: "{{ devmachine_nexus_fqdn }}", proxy: intern}` in `app_privoxy_forward_rules`
  schickt Nexus über den internen Proxy. Wege zu Nexus: dnf → intern (`dnf.conf`), podman → intern
  (kein `NO_PROXY`-Eintrag), pip/npm/Maven/Go/pyenv → Privoxy → intern. Maven-`nonProxyHosts`
  und podman-`NO_PROXY` werden aus `common_nexus_no_proxy` abgeleitet und ziehen automatisch mit.
- `nexus_url`, `proxy_url` — abgeleitet; `proxy_url` = `proxy_local_url`.
- `devmachine_dnf_repo_*` — Konfiguration des Nexus-DNF-Repos (Name, URL, GPG).
- `devmachine_npm_registry_url`, `devmachine_pip_index_url`, `devmachine_pyenv_mirror_url` — Mirror-URLs.
- `devmachine_uv_default_index_url` / `devmachine_pipenv_pypi_mirror_url` (Default jeweils
  `devmachine_pip_index_url`) — `UV_DEFAULT_INDEX` für uv und `PIPENV_PYPI_MIRROR` für pipenv; beide
  Tools lesen weder `pip.conf` noch `PIP_INDEX_URL`. Leer = Zeile entfällt (Default pypi.org über
  den Proxy). poetry hat keine globale Variable — dort die Quelle pro Projekt in `pyproject.toml`
  setzen (`[[tool.poetry.source]]`).
- `common_nexus_profile_path` (Default `/etc/profile.d/devmachine-nexus.sh`), `common_nexus_no_proxy`
  (Default `localhost,127.0.0.1`) — Inhalt des Profile-Snippets (`PIP_INDEX_URL`, `UV_DEFAULT_INDEX`,
  `PIPENV_PYPI_MIRROR`, `HTTP(S)_PROXY`, `NO_PROXY`).

`common_packages`-Rolle:

- `common_packages_dnf_config_path` (Default `/etc/dnf/dnf.conf`) — die Datei, die dnf auf RHEL 9
  liest; `/etc/yum.conf` ist nur ein Symlink darauf. Eine von älteren Rollenversionen geschriebene
  `/etc/dnf.conf` (wird von dnf nie gelesen) entfernt die Rolle.
- `common_packages_proxy_url` (Default `{{ proxy_intern_url }}`) — wird als `proxy=` in dnf.conf eingetragen.
- `common_packages_gpgcheck`, `common_packages_installonly_limit`, `common_packages_clean_requirements_on_remove`,
  `common_packages_keepcache`, `common_packages_best`, `common_packages_skip_if_unavailable` — dnf-Optionen.
- `common_packages_full_update_enabled` (Default `false`) — wenn `true`, läuft `dnf update *`
  bei jedem Playbook-Run. Sonst Update-Task wird übersprungen.

`common_sysctl`-Rolle:

- `common_sysctl_inotify_max_user_watches` (Default `1048576`) — IDE-Indexing in großen Repos.
- `common_sysctl_inotify_max_user_instances` (Default `8192`).
- `common_sysctl_vm_max_map_count` (Default `262144`) — IntelliJ/Elasticsearch/Container-Workloads.
- `common_sysctl_fs_file_max` (Default `2097152`).

`common_locale`-Rolle:

- `common_locale_timezone` (Default `Europe/Berlin`) — via `timedatectl`.
- `common_locale_lang` (Default `de_DE.UTF-8`) — via `localectl`, inkl. `glibc-langpack-<lang>`.
- `common_locale_keymap` (Default `de`) — Konsolen-Keymap.

`app_cli`-Rolle:

- `app_cli_packages` — Liste der CLI-Tools (Default: htop, tmux, jq, ripgrep, fd-find,
  bind-utils, lsof, tcpdump, rsync, tree, vim-enhanced, mosh, bash-completion, wget, which, file).
- `app_cli_mosh_open_firewall` / `app_cli_mosh_firewall_port_min` / `app_cli_mosh_firewall_port_max`
  — UDP-Range für mosh (Default `60000-61000/udp`).

`common_dev_firewall`-Rolle:

- `common_dev_firewall_enabled` (Default `true`) — Gating-Flag.
- `common_dev_firewall_tcp_ports` (Default `[]`) — Liste von Ports/Ranges (Strings wie `"3000"`
  oder `"3000-3010"`), die in firewalld permanent für TCP geöffnet werden. firewalld wird
  per Handler einmalig reloaded wenn ein Port hinzukam.
- `common_dev_firewall_udp_ports` (Default `[]`) — dito für UDP.
- Typische Frontend-Dev-Server-Ports (3000/5173/8080/4200/8000) als Vorschlag in den Defaults
  kommentiert — du aktivierst nur was du brauchst, pro host_vars.

`common_sshd`-Rolle:

- `common_sshd_dropin_path` — Pfad des sshd-Drop-ins (Default `/etc/ssh/sshd_config.d/50-devmachine.conf`).
- `common_sshd_client_alive_interval` / `common_sshd_client_alive_count_max` — Keepalive für
  Remote-Dev-Sessions (Default `60` / `3`).
- `common_sshd_max_startups`, `common_sshd_max_sessions` — Multiplex-Limits (defaults `100:30:200`
  und `20`, damit VS Code Remote-SSH genug parallele Channels öffnen kann).
- `common_sshd_tcp_keepalive`, `common_sshd_compression`, `common_sshd_use_dns` — Performance auf
  schlechten Netzen (Compression an, DNS-Lookup beim Login aus).
- `common_sshd_allow_agent_forwarding`, `common_sshd_allow_tcp_forwarding`, `common_sshd_x11_forwarding`
  — Forwarding-Policy.

`common_xrdp`-Rolle:

- `common_xrdp_packages`
- `common_xrdp_xfce_packages`
- `common_xrdp_service_name`
- `common_xrdp_firewall_port`
- `common_xrdp_open_firewall`
- `common_xrdp_xsession_command`
- `common_xrdp_skel_enabled`
- `common_xrdp_selinux_restorecon`
- `common_xrdp_ini_entries`
- `common_xrdp_sesman_ini_entries`

`common_storage`-Rolle:

Concern 1 — root LV mit freiem VG-Platz erweitern (Default **on**, no-op wenn nichts frei):

- `common_storage_grow_root_enabled` (Default `true`)
- `common_storage_grow_root_vg` (Default `vg0`) — VG in der das Ziel-LV liegt
- `common_storage_grow_root_lv` (Default `root`) — LV das erweitert wird (online XFS/ext4-Grow)

Concern 2 — TMPDIR umlenken (Default **off**):

- `common_storage_tmpdir_path` (Default `""`) — leer entfernt eine `TMPDIR=`-Zeile aus
  `/etc/environment`. Nur setzen, wenn `/tmp` `noexec` bleiben muss.

Concern 3 — `noexec` von `/tmp` entfernen (Default **on**):

- `common_storage_tmp_remove_noexec` (Default `true`)
- `common_storage_tmp_mount_options`

Übergreifend:

- `vm_owner` — Liste mit genau einem User. In dessen Home liegen Apps, Workspace und Toolchains,
  und für ihn werden die VS Code-Extensions installiert.
- `user_data` — Liste mit den Daten je User; der Eintrag mit `username == vm_owner[0]` wird
  verwendet (`common_vm_owner_facts`):

  ```yaml
  user_data:
    - username: huhu
      fullname: Hu Hu
      email: huhu@firma.intern
      ssh_keys:               # beliebig viele; der erste ist der Standard-Key
        - filename: id_ed25519
          pubkey: "ssh-ed25519 AAAA… huhu@firma.intern"
          privkey: |          # passphrase-verschlüsselt, Passphrase kennt nur der User
            -----BEGIN OPENSSH PRIVATE KEY-----
            …
        - filename: id_ed25519_github
          pubkey: "ssh-ed25519 AAAA… huhu@github"
          privkey: |
            -----BEGIN OPENSSH PRIVATE KEY-----
            …
      password_hash: "$6$…"   # optional, siehe „Login-Passwort“
  ```

  - `ssh_keys[*].filename` (Pflicht): Dateiname unter `~/.ssh/`, nur Buchstaben, Ziffern und
    `._-`, nicht auf `.pub` endend, eindeutig. `pubkey`/`privkey` sind optional (nur `pubkey` =
    nur die `.pub`-Datei). Verstöße brechen den Lauf in `common_vm_owner_facts` ab.
  - Alte Form mit genau einem Key bleibt gültig: `ssh_keyfilename`, `ssh_pubkey`, `ssh_privkey`
    direkt im User-Eintrag. Ist `ssh_keys` gesetzt, gilt nur `ssh_keys`.
  - Welcher Key für welchen Host: `vm_owner_ssh_proxy_hosts[*].identity_file` (Default: erster
    Key). Für Hosts ohne Eintrag bietet der Agent alle geladenen Keys an.

Login-Passwort (`common_vm_owner_password`):

Das Linux-Passwort von `vm_owner[0]` (u.a. für den xrdp-Login) wird aus einem **Hash** gesetzt, den
der User selbst erzeugt — das Klartext-Passwort sieht weder der Admin noch das Repo:

1. Der User erzeugt den Hash (Eingabe ohne Echo, landet nicht in der Shell-History):
   ```bash
   openssl passwd -6
   ```
2. Die Ausgabe (`$6$…`) kommt als `password_hash` in seinen `user_data`-Eintrag, z.B. per PR.
   Empfohlen: zusätzlich mit `ansible-vault encrypt_string` verschlüsseln, denn ein Hash im
   Repo lässt sich offline per Brute Force angreifen — ein starkes Passwort ist Pflicht.

- Akzeptiert werden nur crypt-Hashes (`$6$` SHA-512, `$y$` yescrypt, `$5$` SHA-256). Ein
  versehentlich eingetragenes Klartext-Passwort bricht den Lauf ab, bevor es `/etc/shadow` erreicht.
- `common_vm_owner_password_update` (Default `always`): Das Inventory ist maßgeblich — ein
  späteres `passwd` auf der Maschine wird beim nächsten Lauf zurückgesetzt. Passwortwechsel also
  über einen neuen Hash im Repo.
- Ohne `password_hash` bleibt das Passwort unverändert (Hinweis im Lauf).

SSH-Key für GitLab/GitHub (`app_keyring` + gnome-keyring):

Der Private Key liegt **passphrase-verschlüsselt** im Repo; die Passphrase kennt nur der User.
Ansible kann ihn nicht entschlüsseln (es kennt nur den Passwort-Hash) — das passiert erst beim
Login des Users über gnome-keyring.

1. Der User erzeugt den Key auf seinem eigenen Rechner. Als Passphrase am besten **dasselbe
   Passwort wie für den `password_hash`** — dann entsperrt der Login später alles ohne Rückfrage:
   ```bash
   ssh-keygen -t ed25519 -C huhu@firma.intern -f ./id_ed25519
   ```
   Einen bestehenden Key ohne Passphrase vorher verschlüsseln: `ssh-keygen -p -f ./id_ed25519`.
   **Nie einen Key ohne Passphrase ins Repo legen** — er wäre für jeden mit Lesezugriff nutzbar.
2. Je Key einen Eintrag in `ssh_keys`: `filename: id_ed25519`, `id_ed25519.pub` → `pubkey`,
   Inhalt von `id_ed25519` → `privkey` (Block-Scalar `|`, alle Zeilen eingerückt, siehe Beispiel
   oben). Weitere Keys (z.B. für GitHub) genauso. Per PR einreichen.
3. Den Public Key in GitLab/GitHub hinterlegen (*Preferences → SSH Keys*).
4. Nach dem Lauf liegt jeder Key unter `~/.ssh/<filename>` (Modus `0600`, weiterhin
   verschlüsselt). `pam_gnome_keyring` (xrdp, sshd) entsperrt beim Login den Login-Keyring mit dem
   Login-Passwort; `SSH_AUTH_SOCK` zeigt auf den ssh-agent von gnome-keyring.
5. Beim ersten `git clone`/`ssh -T git@gitlab.firma.intern` fragt gnome-keyring einmal nach der
   Key-Passphrase (bei mehreren Keys einmal je Key). Haken bei **„Automatisch entsperren, wenn
   ich angemeldet bin“** setzen — die Passphrase landet verschlüsselt im Login-Keyring, ab dann
   ist der Key nach jedem Login ohne Rückfrage nutzbar.

Hinweise:

- Der automatische Unlock braucht einen Login **mit Passwort** (xrdp, `ssh` mit Passwort). Bei
  SSH-Login per Key gibt es kein Passwort für PAM; dann bleibt der Keyring gesperrt und ssh fragt
  nach der Passphrase.
- Wird das Login-Passwort über einen neuen `password_hash` geändert, behält der Login-Keyring das
  **alte** Passwort (der Hash wird direkt gesetzt, gnome-keyring bekommt davon nichts mit). Beim
  nächsten Login fragt der Desktop dann nach dem alten Keyring-Passwort; dort eingeben und in
  Seahorse (*Passwörter und Schlüssel → Anmeldung → Passwort ändern*) auf das neue setzen.
  Alternativ `~/.local/share/keyrings/login.keyring` löschen — dabei gehen gespeicherte
  Passphrasen und HTTPS-Tokens (`git-credential-libsecret`) verloren.
- Root auf der Maschine sieht nur die verschlüsselte Datei; die Passphrase steht nirgends im
  Klartext auf der Platte.
- Noch nicht auf einer RHEL-9.6-Maschine unter xrdp/XFCE durchgetestet — beim ersten Host prüfen.

Empfohlen: nur `devmachine_nexus_fqdn` und die `proxy_*_host`/`proxy_*_port` setzen; die übrigen
Nexus-/Proxy-URLs werden standardmäßig daraus abgeleitet.

Passwordless sudo für `vm_owner[0]` ist **disabled by default**; setze `common_sudo_nopasswd: true`
um es zu aktivieren.

Alle per-User-Tasks (Workspace, `~/.npmrc`, `~/.pip/pip.conf`, VS Code-Extensions, sudo, Git-Identity,
xrdp-`.xsession`, podman rootless, etc.) laufen für `vm_owner[0]`.

Git-Workspace:

- SSH-Key + `~/.ssh/`-Anlage liegen in `app_keyring`; `app_git` setzt nur git-Identity/Config
  und deployed das Clone-Autostart-Script.
- Host-Keys werden nicht vorab gepinnt — das Clone-Script nutzt `StrictHostKeyChecking=accept-new`
  (TOFU beim ersten Connect, ab dem zweiten Clone strikt). Wer pinnen will, kann `~/.ssh/known_hosts`
  selbst befüllen (z.B. per host_vars).
- Repos werden über `app_git_repos` als Liste von `{repo, target}`-Dicts konfiguriert. `target`
  ist immer ein absoluter Pfad **unter `app_git_target_root`** (Default: Home von `vm_owner[0]`).
- Geklont wird beim ersten User-Login durch das Autostart-Script (nicht im Ansible-Run): es lädt
  alle Keys mit `privkey` via `ssh-add` in den gnome-keyring-Agent, klont alle Repos und löscht
  sich selbst, sobald jedes `target/.git` existiert. Hat kein Key in `user_data` einen `privkey`,
  gibt die Rolle einen Hinweis aus und das Autostart wird nicht deployed.
- Klon-Befehl im Script: `GIT_SSH_COMMAND` mit `StrictHostKeyChecking=accept-new`, ohne festes
  `-i` — der Agent bietet alle geladenen Keys an, `IdentityFile`-Einträge aus `~/.ssh/config`
  (`vm_owner_ssh_proxy_hosts`) gelten weiter. Bereits geklonte Repos werden geskippt.

pyenv + Python (rolle `app_pyenv`):

- Lädt pyenv-Tarball aus dem Nexus (Default `raw/pyenv/pyenv-2.6.31.tar.gz`), entpackt nach
  `~vm_owner/.pyenv` mit `--strip-components=1`.
- Schreibt `/etc/profile.d/app-pyenv.sh` (setzt `PYENV_ROOT`, `PATH`, `PYTHON_BUILD_MIRROR_URL`,
  führt `pyenv init` aus, sobald der User einloggt).
- Installiert `app_pyenv_python_versions` (Default `[3.14.5, 3.12.13]`) idempotent via `pyenv install --skip-existing`
  unter Nutzung des Nexus-Python-Source-Mirrors und des konfigurierten HTTP/HTTPS-Proxys.
- Setzt die installierte Version per `pyenv global` als Default für `vm_owner[0]`.

Java (rolle `app_java`):

- Installiert OpenJDK-Devel-Pakete via dnf aus dem RHEL 9.6 AppStream (Default 21 + 17).
- Setzt die in `app_java_default_version` gewählte Version über `alternatives --set java/javac`
  als System-Default (Default 21).
- Schreibt `/etc/profile.d/app-java.sh` mit `JAVA_HOME=/usr/lib/jvm/java-<version>-openjdk`
  und prepend `$JAVA_HOME/bin` an `PATH`.
- Für neuere LTS (z. B. 25) sobald in RHEL 9.6 AppStream verfügbar einfach
  `app_java_packages` in host_vars erweitern. Alternativen ohne dnf (Adoptium Temurin / Red Hat
  Build / Azul Zulu / Corretto / Liberica) müssten als Tarball aus Nexus eingebunden werden —
  aktuell nicht im Scope der Rolle.

Maven (rolle `app_maven`):

- Lädt Apache-Maven-Tarball aus dem Nexus (Default `raw/maven/apache-maven-3.9.16-bin.tar.gz`),
  entpackt nach `/opt/apache-maven-<version>`.
- Symlinkt `/usr/local/bin/mvn` und schreibt `/etc/profile.d/app-maven.sh` (`M2_HOME`, `PATH`).
- Schreibt `~vm_owner/.m2/settings.xml` mit zwei `<proxy>`-Einträgen (http + https) für den
  konfigurierten Corporate-Proxy und einem `<mirror mirrorOf="*">` auf das Nexus-Maven-Repository.
  Damit gehen sowohl Dependency-Resolution als auch Plugin-Downloads über Nexus via Proxy.

nvm + Node.js (rolle `app_nvm`):

- Entpackt den per `tools/download-tools.sh` gebündelten nvm-Tarball nach `~vm_owner/.nvm`.
- Schreibt `/etc/profile.d/app-nvm.sh` (setzt `NVM_DIR`, optional `NVM_NODEJS_ORG_MIRROR`, sourct `nvm.sh`).
- Entpackt die gebündelten Node-Binaries für `app_nvm_node_versions` (Default `[v24.15.0, v22.22.3]`)
  direkt nach `~/.nvm/versions/node/<version>/` — ohne `nvm install` und ohne Mirror.
- Setzt die Version per `nvm alias default` als Default für `vm_owner[0]`.

Podman rootless:

- Rolle `app_podman` installiert podman + slirp4netns/fuse-overlayfs/crun + `policycoreutils-python-utils`.
- Container-Storage liegt an den Standard-Orten (`/var/lib/containers/storage` für root,
  `~/.local/share/containers/storage` rootless), steuerbar via `app_podman_root_graphroot` /
  `app_podman_user_graphroot`. Die SELinux-Policy kennt diese Pfade bereits.
- `/etc/containers/registries.conf` enthält Harbor (`app_podman_harbor_host`) als ersten
  Eintrag in `unqualified-search-registries`. Harbor wird über den bereits konfigurierten
  HTTP/HTTPS-Proxy aus `/etc/profile.d/devmachine-nexus.sh` erreicht.
- Eine extern übergebene `app_podman_auth_json` (host_vars mit `!vault`-Block,
  `-e @secrets.vault.yml`, oder `--extra-vars`) wird nach `/root/.config/containers/auth.json` und
  `~vm_owner/.config/containers/auth.json` (Mode 0600) deployed. Format wie Docker/Podman:
  ```yaml
  app_podman_auth_json:
    auths:
      harbor.example.com:
        auth: "<base64(user:password)>"
  ```
  Vault-Datei mit `ansible-vault create <pfad>` anlegen. Fehlt sie, gibt die Rolle einen
  Hinweis aus und überspringt das auth.json-Deployment ohne Fehler.
- Trägt `vm_owner[0]` in `/etc/subuid` und `/etc/subgid` ein (Default-Range
  `100000-165535`, konfigurierbar über `podman_subuid_start`/`podman_subuid_count`).
- `loginctl enable-linger {{ vm_owner[0] }}` damit User-Systemd-Services (z. B. `podman generate
  systemd`-Units) ohne aktiven Login laufen.
- Verifiziert anschließend `podman info` als `vm_owner[0]` (abschaltbar mit
  `podman_verify_rootless: false`).
- Optionaler Docker-CLI-Shim via `podman_docker_compat: true` (installiert `podman-docker`).

xrdp / XFCE:

- Rolle `common_xrdp` installiert XFCE + xrdp, aktiviert den Service und legt für `vm_owner[0]`
  `~/.xsession` **und** `~/.Xclients` an, beide mit `exec xfce4-session`.
- `/etc/skel/.xsession` und `/etc/skel/.Xclients` werden als Defaults für zukünftig angelegte
  User gesetzt (abschaltbar via `common_xrdp_skel_enabled: false`).
- `/etc/xrdp/xrdp.ini` und `/etc/xrdp/sesman.ini` werden via `ini_file` punktuell angepasst
  (`common_xrdp_ini_entries` / `common_xrdp_sesman_ini_entries`). Defaults:
  - `[Globals] security_layer=negotiate`
  - Perf-Tuning für schwache Netze: `tcp_nodelay=true`, `tcp_keepalive=true`,
    `bitmap_compression=true`, `bulk_compression=true`, `new_cursors=true`, `max_bpp=24`
  - `[Security] AllowRootLogin=false`
  - Bei Änderung wird der `xrdp`-Service via Handler neu gestartet.
- SELinux: das `xrdp-selinux`-Paket bringt die Policy mit; zusätzlich wird `restorecon -RvF`
  auf `/etc/xrdp` und die xrdp-Binaries angewendet (abschaltbar via `common_xrdp_selinux_restorecon: false`).
- Der xrdp-Login geht über PAM, daher benötigt `vm_owner[0]` ein gesetztes Linux-Passwort
  (wird **nicht** durch die Rolle gesetzt).
- Falls firewalld aktiv ist, öffnet die Rolle TCP 3389 permanent und lädt firewalld neu.
- xrdp- und XFCE-Pakete müssen über das konfigurierte DNF-Repository auflösbar sein
  (RHEL 9.6 hat XFCE/xrdp nicht in den Standard-Repos — typischerweise EPEL oder ein
  entsprechender Nexus-Mirror).

Storage:

`common_storage` hat drei unabhängige Concerns:

- **Concern 1 — root LV erweitern** (Default aktiv): nutzt freien Platz in einer bestehenden VG
  (Default `vg0`) um das Root-LV (Default `root`) zu vergrößern. Online-Grow für XFS / ext4 über
  `community.general.lvol` mit `size: +100%FREE resizefs: true`. No-op wenn die VG nicht existiert
  oder 0 Byte free hat. Deaktivieren via `common_storage_grow_root_enabled: false`.
- **Concern 2 — TMPDIR** (Default aus): `common_storage_tmpdir_path` setzt `TMPDIR` systemweit in
  `/etc/environment`. Leer (Default) entfernt den Eintrag.
- **Concern 3 — `/tmp` ohne `noexec`** (Default aktiv): systemd-Drop-in für `tmp.mount` bzw.
  Umschreiben des `/etc/fstab`-Eintrags; Änderungen lösen einen Reboot aus.

Eine separate Daten-Disk (früher `/mnt/data`) wird nicht mehr eingerichtet. Alles liegt im Home
von `vm_owner[0]`:

- App-Installs und Paket-Staging unter `~/apps/...` (`app_intellij`, `app_postman`, `app_nextcloud`,
  `app_keepassxc`, `app_maven`, `app_go`; Staging von `app_vscode`, `app_intellij`, `app_chrome`,
  `app_postman` unter `~/apps/packages`).
- Toolchains an ihren Standard-Orten: `~/.nvm`, `~/.pyenv`, `~/.m2` (inkl. `repository`), `~/go`.
- Workspace `~/work`, Nextcloud-Sync `~/nc`.

**Migration bestehender Hosts mit `/mnt/data`:** Die Rollen legen keine Symlinks mehr auf die
Daten-Disk an und räumen alte auch nicht ab. Vor dem ersten Lauf die alten Symlinks im Home
(`~/.cache`, `~/.local`, `~/.npm`, `~/.pip`, `~/node_modules`, `~/.npm-global`, `~/.vscode*`,
`~/.m2`, `~/.java`, `~/.nvm`, `~/.pyenv`, `~/work`) durch echte Verzeichnisse ersetzen, z.B.
`rm ~/.m2 && rsync -a /mnt/data/maven/ ~/.m2/`. Danach den Mount aus `/etc/fstab` entfernen.

Workspace:

- `vm_owner[0]` bekommt einen Workspace unter `{{ app_workspace_root }}` (Default `~/work`).
  Ein Symlink `~/{{ app_workspace_link_name }}` entsteht nur bei abweichendem `app_workspace_root`.

## Ausführung

```bash
ansible-playbook playbooks/devmachine.yml \
  -e target_hosts=localhost \
  -e '{"vm_owner": ["huhu"]}'
```

Für Remote-Hosts den User-Namen in `inventory/host_vars/<hostname>/main.yml` setzen:

```yaml
# inventory/host_vars/myserver/main.yml
vm_owner:
  - huhu
```

```bash
ansible-playbook playbooks/devmachine.yml
```

### Inventory-Struktur

`ansible.cfg` zeigt auf `inventory/hosts.ini`. Ansible liest die Variablen-Ordner
automatisch neben der Inventory-Datei ein:

```
inventory/
├── hosts.ini
├── group_vars/
│   ├── all/main.yml            # alle Hosts (inkl. localhost)
│   └── devmachines/
│       ├── main.yml            # Gruppe [devmachines], z.B. Nexus-/Proxy-Endpoints
│       └── vault.yml           # optional, ansible-vault-verschlüsselt
└── host_vars/
    └── <hostname>/
        ├── main.yml            # z.B. vm_owner
        └── vault.yml           # optional, ansible-vault-verschlüsselt
```

Rangfolge (niedrig → hoch): Rollen-`defaults/` < `group_vars/all` < `group_vars/<gruppe>`
< `host_vars/<host>` < `-e`/`--extra-vars`.

Secrets kommen verschlüsselt in eine `vault.yml` neben der `main.yml`
(`ansible-vault create inventory/group_vars/devmachines/vault.yml`). Lege sie mit dem
Präfix `vault_` ab und referenziere sie in `main.yml`, z.B.
`app_podman_auth_json: "{{ vault_app_podman_auth_json }}"`. Beim Lauf
`--ask-vault-pass` angeben.

