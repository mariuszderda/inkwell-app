# Inkwell: wdrożenie i utrzymanie aplikacji

[![CI](https://github.com/mariuszderda/inkwell-app/actions/workflows/ci.yml/badge.svg)](https://github.com/mariuszderda/inkwell-app/actions/workflows/ci.yml)
[![Watchdog](https://github.com/mariuszderda/inkwell-app/actions/workflows/watchdog.yml/badge.svg)](https://github.com/mariuszderda/inkwell-app/actions/workflows/watchdog.yml)

Projekt zaliczeniowy z przedmiotu **DevOps i automatyzacje**. Aplikacja Inkwell (klon Medium w Django) jest budowana, wdrażana i utrzymywana w Google Cloud bez ręcznych kroków:

```
github ──► aplikacja ──► IaC ──► wdrożenie ──► maintenance
                     (automatycznie)
```

Gdy cały klaster przestaje działać, system sam to wykrywa, stawia nową infrastrukturę od zera i przywraca dane.

| | |
|---|---|
| **Aplikacja** | http://inkwell-app.duckdns.org (statyczny IP `34.118.119.196`) |
| **Chmura** | Google Cloud, region `europe-central2` (Warszawa) |
| **Klaster** | Kubernetes w dystrybucji k3s: 1 serwer + 2 workery |

---

## Spis treści

1. [Architektura](#architektura)
2. [Technologie](#technologie)
3. [Struktura repozytorium](#struktura-repozytorium)
4. [Praca lokalna](#praca-lokalna)
5. [Wdrożenie w chmurze od zera](#wdrożenie-w-chmurze-od-zera)
6. [Codzienna obsługa](#codzienna-obsługa)
7. [CI/CD](#cicd)
8. [Automatyczna odbudowa (strażnik)](#automatyczna-odbudowa-strażnik)
9. [Dane: trwały dysk, backup i odtwarzanie](#dane-trwały-dysk-backup-i-odtwarzanie)
10. [Odporność i skalowanie](#odporność-i-skalowanie)
11. [Bezpieczeństwo](#bezpieczeństwo)
12. [Wyniki pomiarów](#wyniki-pomiarów)
13. [Kompromisy i ograniczenia](#kompromisy-i-ograniczenia)
14. [Rozwiązywanie problemów](#rozwiązywanie-problemów)
15. [Zespół](#zespół)

---

## Architektura

```mermaid
flowchart TB
    user([Użytkownik]) -->|HTTP 80 / HTTPS 443| ip[Statyczny IP<br/>34.118.119.196]

    subgraph gcp[Google Cloud · europe-central2]
        subgraph vpc[VPC inkwell-vpc · 10.10.0.0/24]
            subgraph master[k3s-master · serwer]
                traefik[Traefik<br/>Ingress]
                pg[(Postgres<br/>StatefulSet)]
            end
            subgraph w1[k3s-worker-1]
                web1[web · Django]
            end
            subgraph w2[k3s-worker-2]
                web2[web · Django]
                worker[worker · Celery]
                redis[(Redis<br/>kolejka)]
            end
        end
        disk[(Dysk GCP<br/>inkwell-pgdata)]
        bucket[(Bucket GCS<br/>backupy)]
    end

    ip --> traefik
    traefik --> web1 & web2
    web1 & web2 --> pg
    web1 & web2 -.->|zadania| redis
    worker -.-> redis
    worker --> pg
    pg --- disk
    pg -->|pg_dump co godzinę| bucket
```

Rozkład podów na workerach wybiera scheduler Kubernetesa, więc może się różnić od rysunku. Stałe są dwa elementy: **Traefik i Postgres zawsze stoją na serwerze**, bo do niego przypięty jest statyczny IP i trwały dysk.

### Zasoby trwałe i jednorazowe

Całe rozwiązanie opiera się na jednym podziale:

| Trwałe: tworzone raz, nigdy nie usuwane | Jednorazowe: usuwane i odbudowywane |
|---|---|
| sieć VPC, podsieć, reguły firewalla | 3 maszyny wirtualne |
| statyczny adres IP | klaster k3s |
| bucket z backupami | wszystkie obiekty Kubernetesa |
| dysk z danymi Postgresa | |

Awaria dotyczy wyłącznie prawej kolumny, a jej odtworzenie to jedno polecenie.

---

## Technologie

| Warstwa | Narzędzie | Rola |
|---|---|---|
| Aplikacja | Django 5, gunicorn, Celery | aplikacja webowa i zadania w tle |
| Dane | PostgreSQL 16, Redis | baza danych, kolejka zadań |
| Kontenery | Docker (multi-stage, użytkownik nie-root), docker compose | obraz aplikacji, praca lokalna |
| Rejestr | GitHub Container Registry | obrazy z tagiem równym SHA commita |
| Infrastruktura | Ansible + kolekcja `google.cloud` | sieć, firewall, IP, bucket, dysk, maszyny |
| Konfiguracja | Ansible | k3s, montaż dysku, wdrożenie aplikacji, odtwarzanie |
| Orkiestracja | Kubernetes (k3s) | Traefik, local-path, metrics-server, NetworkPolicy w zestawie |
| CI/CD | GitHub Actions | testy, build, push, wdrożenie, testy dymne |
| Sekrety | Ansible Vault | hasła i klucze zaszyfrowane w repozytorium |
| Dostęp do chmury | Workload Identity Federation, OS Login | logowanie bez długożyjących kluczy |

**Dlaczego k3s, a nie „czysty” Kubernetes:** k3s to certyfikowana dystrybucja Kubernetesa, która instaluje się jednym poleceniem, mieści na małych maszynach i zawiera Ingress, magazyn i metryki. Manifesty w `k8s/` to standardowe API Kubernetesa, więc działają także na GKE czy innym klastrze.

---

## Struktura repozytorium

```
.
├── .github/workflows/
│   ├── ci.yml                 # testy → build → push → deploy
│   └── watchdog.yml           # wykrywanie awarii i odbudowa
├── ansible/
│   ├── ansible.cfg
│   ├── requirements.yml       # kolekcje w przypiętych wersjach
│   ├── inventory/
│   │   ├── gcp.yml            # dynamiczne inventory (etykiety GCP)
│   │   └── group_vars/all/
│   │       ├── main.yml       # zmienne projektu
│   │       └── vault.yml      # sekrety (zaszyfrowane)
│   ├── playbooks/
│   │   ├── infra-base.yml     # zasoby trwałe
│   │   ├── infra-compute.yml  # maszyny
│   │   ├── k3s.yml            # klaster + kubeconfig
│   │   ├── app.yml            # aplikacja + odtwarzanie + backup
│   │   ├── smoke.yml          # testy dymne
│   │   ├── site.yml           # wszystko powyżej po kolei
│   │   └── teardown.yml       # usunięcie maszyn
│   └── roles/
│       ├── gcp_network/       # VPC, podsieć, firewall
│       ├── gcp_storage/       # IP, bucket, dysk
│       ├── gcp_compute/       # maszyny (tworzenie i usuwanie)
│       ├── pgdata_disk/       # formatowanie i montaż dysku
│       ├── k3s_server/        # serwer k3s, Traefik, cert-manager
│       ├── k3s_agent/         # workery
│       ├── inkwell_app/       # manifesty i wdrożenie
│       └── inkwell_restore/   # odtwarzanie z backupu
├── app/
│   ├── docker-compose.yml
│   ├── docker-compose.override.yml   # tryb deweloperski (watch)
│   ├── setup_db.sh
│   └── app/                   # kod Django (pyproject.toml, my_medium/)
├── k8s/                       # manifesty (szablony Jinja2)
│   ├── namespace.yml
│   ├── postgres/              # StatefulSet, Service, Secret, PersistentVolume
│   ├── redis/                 # Deployment, Service, NetworkPolicy
│   ├── web/                   # Deployment, worker, HPA, Ingress, Job migracji…
│   └── backup/                # CronJob z pg_dump
└── Dockerfile
```

Pliki w `k8s/` są szablonami. Wartości takie jak hasła czy tag obrazu (`{{ postgres_password }}`, `{{ app_image }}`) podstawia Ansible przy wdrożeniu, dlatego nie stosuje się ich bezpośrednio przez `kubectl apply`.

---

## Praca lokalna

Wymagania: Docker z obsługą `docker compose watch`, `uv`.

```bash
cd app
docker compose up --watch
```

W drugim terminalu, przy pierwszym uruchomieniu:

```bash
docker compose exec web python manage.py migrate
docker compose exec web python manage.py seed --users 20 --articles 100
```

Aplikacja: http://localhost:8000. Zapisany plik `.py` lub szablon trafia do kontenera w sekundę, a zmiana `pyproject.toml` lub `uv.lock` przebudowuje obraz.

| Zmiana | Co zrobić |
|---|---|
| kod, szablony, zależności | nic, `watch` załatwia |
| modele | `uv run --project app python app/my_medium/manage.py makemigrations` lokalnie, potem `migrate` w kontenerze |
| `Dockerfile` lub zmienne środowiskowe | ponowne `docker compose up --watch --build` |

Sprawdzenie w trybie produkcyjnym (gunicorn, bez `DEBUG`):

```bash
docker compose -f docker-compose.yml up --build
```

---

## Wdrożenie w chmurze od zera

### Przygotowanie (raz)

<details>
<summary><b>1. Narzędzia na komputerze</b></summary>

```bash
python3 -m venv ~/.venvs/ansible
~/.venvs/ansible/bin/pip install ansible-core google-auth requests
cd ansible && ansible-galaxy collection install -r requirements.yml -p ./collections
```

Do tego `gcloud` i `kubectl`.
</details>

<details>
<summary><b>2. Projekt GCP i konto serwisowe</b></summary>

```bash
gcloud services enable compute.googleapis.com storage.googleapis.com \
  iamcredentials.googleapis.com sts.googleapis.com
gcloud iam service-accounts create ansible
# role: compute.admin, compute.osAdminLogin, storage.admin, iam.serviceAccountUser
```

Polityka organizacji blokuje tworzenie kluczy kont serwisowych, dlatego dostęp działa przez podszywanie się (`roles/iam.serviceAccountTokenCreator`) lokalnie i przez Workload Identity Federation w GitHub Actions.
</details>

<details>
<summary><b>3. Zmienne środowiskowe (~/.zshrc lub ~/.bashrc)</b></summary>

```bash
export PATH="$HOME/.venvs/ansible/bin:$PATH"
export GCP_AUTH_KIND=application            # lub serviceaccount + GCP_SERVICE_ACCOUNT_FILE
export ANSIBLE_REMOTE_USER=<nazwa z OS Login>
export KUBECONFIG=~/.kube/inkwell-gcp.yaml
```

Nazwę użytkownika OS Login podaje:

```bash
gcloud compute os-login ssh-keys add --key-file ~/.ssh/inkwell.pub
gcloud compute os-login describe-profile --format='value(posixAccounts[0].username)'
```
</details>

<details>
<summary><b>4. Hasło do Vaulta i własny adres IP</b></summary>

Hasło Vaulta otrzymasz od zespołu (menedżer haseł, nigdy przez komunikator):

```bash
printf '%s' 'HASŁO' > ~/.ansible/vault_pass && chmod 600 ~/.ansible/vault_pass
```

SSH i API klastra są otwarte tylko dla adresów z listy `admin_cidrs` w `inventory/group_vars/all/main.yml`. Dopisz swój adres:

```bash
curl -s https://checkip.amazonaws.com
```
</details>

### Uruchomienie

```bash
cd ansible
ansible-playbook playbooks/site.yml
```

`site.yml` wykonuje po kolei:

```mermaid
flowchart LR
    a[infra-base<br/>sieć, IP, bucket, dysk] --> b[infra-compute<br/>3 maszyny]
    b --> c[k3s<br/>montaż dysku, klaster,<br/>kubeconfig]
    c --> d[app<br/>baza, Redis, migracje,<br/>aplikacja, odtwarzanie]
    d --> e[smoke<br/>3 węzły Ready,<br/>aplikacja odpowiada]
```

Każdy playbook jest idempotentny: ponowne uruchomienie na działającym klastrze niczego nie zmienia (`changed=0`, z wyjątkiem Joba migracji, który uruchamia się zawsze).

---

## Codzienna obsługa

**Wyłączenie klastra na noc** (w tej kolejności):

1. GitHub → Settings → Secrets and variables → Actions → Variables: `WATCHDOG_ENABLED` = `false`
2. `ansible-playbook playbooks/teardown.yml`

W odwrotnej kolejności strażnik odbuduje klaster i będzie naliczał koszty. Zasoby trwałe zostają, a kosztują grosze.

**Włączenie:** `ansible-playbook playbooks/site.yml` albo strażnik uruchomiony ręcznie z zaznaczonym `force`. Potem `WATCHDOG_ENABLED` = `true`.

**Po każdej odbudowie** klaster ma nowe certyfikaty, więc lokalny kubeconfig trzeba odświeżyć:

```bash
ansible-playbook playbooks/k3s.yml
```

| Zadanie | Polecenie |
|---|---|
| stan klastra | `kubectl get nodes,pods -n inkwell -o wide` |
| logi aplikacji | `kubectl logs -n inkwell deploy/web --tail=50` |
| backup na żądanie | `kubectl create job --from=cronjob/pg-backup backup-reczny -n inkwell` |
| lista backupów | `gcloud storage ls -l gs://devops-automation-514010-inkwell-backups/` |
| cofnięcie wdrożenia | `kubectl rollout undo deployment/web -n inkwell` |
| dodanie workera | nowa pozycja w `gcp_nodes` (rola `gcp_compute`), potem `infra-compute.yml` i `k3s.yml` |

---

## CI/CD

Każdy `git push` na gałąź `main`:

```mermaid
flowchart LR
    push([git push]) --> test
    subgraph test[test]
        t1[manage.py check] --> t2[makemigrations --check] --> t3[manage.py test]
    end
    test --> build
    subgraph build[build]
        b1[docker build] --> b2[push do GHCR<br/>tag = SHA commita]
    end
    build --> deploy
    subgraph deploy[deploy]
        d1[logowanie do GCP<br/>bez klucza] --> d2[tymczasowy klucz SSH<br/>i reguła firewalla]
        d2 --> d3[app.yml z nowym tagiem] --> d4[testy dymne] --> d5[sprzątanie reguły]
    end
```

- **Testy** działają na tymczasowej bazie Postgres w runnerze. Pull requesty przechodzą tylko przez ten etap.
- **Wersjonowanie:** każdy commit ma własny obraz (`ghcr.io/mariuszderda/inkwell-web:<sha>`), a `latest` wskazuje ostatni zbudowany.
- **Wdrożenie bez przerwy:** `maxUnavailable: 0`, czyli nowy pod przejmuje ruch dopiero po przejściu sondy gotowości.
- **Fallback:** gdy nowa wersja nie przejdzie sond, stare pody działają dalej. Ręczny powrót: `kubectl rollout undo`.
- **Dostęp runnera:** token GCP ważny godzinę, klucz SSH ważny 30 minut, port 22 otwarty tylko dla adresu runnera i zamykany po zakończeniu (także przy błędzie).
- Wdrożenie i strażnik dzielą blokadę `concurrency: cluster`, więc nigdy nie działają jednocześnie.

---

## Automatyczna odbudowa (strażnik)

`watchdog.yml` sprawdza, czy aplikacja odpowiada. Po trzech nieudanych próbach co 30 sekund robi pełną odbudowę:

```mermaid
flowchart TD
    trigger([wyzwalacz]) --> enabled{WATCHDOG_ENABLED<br/>lub force?}
    enabled -->|nie| skip([pominięte])
    enabled -->|tak| probe{aplikacja odpowiada?<br/>3 próby co 30 s}
    probe -->|tak| ok([OK])
    probe -->|nie| recheck{ponowne sprawdzenie<br/>przed startem}
    recheck -->|działa| cancel([anulowane: inna odbudowa<br/>już naprawiła klaster])
    recheck -->|nie działa| rebuild[teardown.yml + site.yml]
    rebuild --> smoke([testy dymne])
```

**Wyzwalacze:**

| Źródło | Uwagi |
|---|---|
| harmonogram GitHub (`*/5 * * * *`) | pomiar: uruchamiał się co 5–15 **godzin**, więc służy tylko jako zapas |
| Cloud Scheduler w GCP (co 3 min) | punktualny, wywołuje workflow przez API GitHuba |
| ręcznie: Actions → Watchdog → Run workflow | opcja `force` działa mimo wyłączonego strażnika |

Dlaczego zawsze pełna odbudowa zamiast naprawy częściowej: jest przewidywalna, przetestowana i nie zostawia klastra w stanie pośrednim.

---

## Dane: trwały dysk, backup i odtwarzanie

| Zdarzenie | Co dzieje się z danymi |
|---|---|
| restart poda Postgresa | dane na tym samym dysku, bez zmian |
| nowa wersja aplikacji | bez zmian (aplikacja jest bezstanowa) |
| utrata całego klastra | dysk `inkwell-pgdata` zostaje (`auto_delete: false`) i jest podpinany do nowego serwera |
| utrata dysku lub błąd człowieka | odtworzenie z ostatniego backupu w buckecie |

**Backup:** CronJob `pg-backup` co godzinę wykonuje `pg_dump` i zapisuje dwa pliki: `inkwell-<data>.dump` oraz `latest.dump`. Bucket automatycznie usuwa zrzuty starsze niż 14 dni. Pod dostaje się do bucketu przez konto serwisowe węzłów, bez żadnego klucza.

**Odtwarzanie** (rola `inkwell_restore`) uruchamia się tylko wtedy, gdy baza **była pusta przed migracjami**. Dzięki temu backup nigdy nie nadpisze danych z dysku. Backup włączany jest dopiero po odtworzeniu, żeby pusta baza nie nadpisała `latest.dump`.

| Stan bazy przy wdrożeniu | Akcja |
|---|---|
| ma dane | nic |
| pusta, jest backup | odtworzenie z `latest.dump` |
| pusta, brak backupu | dane testowe (`manage.py seed`) |

Dysk formatowany jest tylko wtedy, gdy nie ma systemu plików. Rola `pgdata_disk` celowo **nie** używa `force`.

---

## Odporność i skalowanie

| Mechanizm | Efekt |
|---|---|
| min. 2 repliki aplikacji, `topologySpreadConstraints` | repliki na różnych węzłach, awaria jednego nie wyłącza aplikacji |
| HPA (2–6 replik, próg 70% CPU) | automatyczne dokładanie podów przy obciążeniu |
| osobne sondy `/healthz` i `/readyz` | restart tylko przy zawieszeniu, wyłączenie z ruchu tylko przy braku bazy |
| Redis poza sondą gotowości | awaria kolejki nie wyłącza aplikacji |
| gunicorn: 2 workery × 4 wątki | wolne żądanie nie blokuje sond |
| Traefik przypięty do serwera | awaria workera nie odcina wejścia z internetu |
| strażnik | odbudowa po utracie całego klastra |

Skalowanie działa na dwóch poziomach: **pody** automatycznie (HPA), **węzły** przez IaC (nowa pozycja na liście maszyn i dwa playbooki).

---

## Bezpieczeństwo

- **Brak długożyjących kluczy do chmury w GitHubie:** Workload Identity Federation z warunkiem ograniczającym dostęp do tego jednego repozytorium.
- **OS Login:** dostęp SSH wynika z ról IAM, a nie z kluczy w metadanych. Odebranie roli odcina dostęp do wszystkich maszyn naraz.
- **Firewall:** SSH (22) i API klastra (6443) tylko z adresów zespołu; HTTP/HTTPS publicznie; ruch wewnętrzny tylko z podsieci klastra. Runner CI otwiera sobie port 22 na czas jednego uruchomienia.
- **Sekrety:** Ansible Vault w repozytorium, Kubernetes `Secret` w klastrze, `no_log` w zadaniach z hasłami. Obraz nie zawiera żadnych sekretów, dlatego może być publiczny.
- **NetworkPolicy:** do Redisa łączą się wyłącznie pody `app=web` i `app=worker`.
- **Kontenery:** obraz multi-stage, proces jako użytkownik nie-root (UID 10001).
- **HTTPS:** cert-manager + Let's Encrypt dla `inkwell-app.duckdns.org`. ⏳ *w trakcie wdrażania*

---

## Wyniki pomiarów

| Pomiar | Wynik |
|---|---|
| odbudowa warstwy maszyn (`infra-compute.yml`) | ~1 min |
| odbudowa całości od zera (`site.yml`) | ~4 min |
| RTO z wykryciem przez strażnika | ⏳ *do uzupełnienia po teście z Cloud Scheduler* |
| RPO przy odbudowie klastra (trwały dysk) | ~0 |
| RPO przy utracie dysku (backup) | do 1 godziny |
| test obciążeniowy `ab -t 180 -c 50` | 5008 żądań, **0 błędów**, 31 żądań/s |
| awaria workera z aplikacją i Redisem | aplikacja odpowiada bez przerwy |

---

## Kompromisy i ograniczenia

Świadome decyzje, nie przeoczenia:

- **Jeden serwer k3s.** Jego awaria wyłącza klaster, a ratuje strażnik. Wysoka dostępność wymagałaby 3 serwerów (etcd działa na zasadzie większości, więc 2 serwery są gorsze niż 1) oraz load balancera GCP.
- **Jedna instancja Postgresa** przypięta do serwera razem z dyskiem. Awaria serwera i tak kładzie klaster, więc nie dochodzi nowy słaby punkt. Replikacja (CloudNativePG) to możliwy kolejny krok.
- **Pojedynczy Redis** przechowuje tylko kolejkę. Zadania czekające w chwili awarii przepadają.
- **Harmonogram GitHub Actions jest zawodny** (pomiar powyżej), dlatego strażnik ma zewnętrzny wyzwalacz.
- **Dysk strefowy:** przy awarii strefy `europe-central2-a` ratunkiem jest backup z bucketu.
- **Weryfikacja kluczy hostów SSH wyłączona,** bo maszyny są jednorazowe i przy każdej odbudowie mają nowe klucze.

---

## Rozwiązywanie problemów

| Objaw | Przyczyna | Rozwiązanie |
|---|---|---|
| `x509: certificate signed by unknown authority` | klaster odbudowany, stary kubeconfig | `ansible-playbook playbooks/k3s.yml` |
| `connection refused` na `0.0.0.0:<port>` | `kubectl` pyta lokalne k3d | `export KUBECONFIG=~/.kube/inkwell-gcp.yaml` |
| Ansible wisi na „Czekaj na połączenie” | zmienił się Twój publiczny IP | popraw `admin_cidrs`, uruchom `infra-base.yml` |
| `Permission denied (publickey)` jako `mario` | brak `ANSIBLE_REMOTE_USER` | `source ~/.zshrc` |
| `provided hosts list is empty` | uruchomienie spoza `ansible/` albo brak maszyn | `cd ansible`, sprawdź `ansible-inventory --graph` |
| pod `0/1 Running` | nie przechodzi `/readyz` | `kubectl describe pod` → sekcja Events, potem `kubectl logs` |
| `ImagePullBackOff` | zła nazwa lub tag obrazu | `kubectl describe pod`, porównaj z tagami w GHCR |

Zasada diagnozy: `get` (jaki stan?) → `describe` (zdarzenia: dlaczego?) → `logs` (co mówi aplikacja?).

---

## Zespół

| Obszar | Zakres | Osoby |
|---|---|---|
| IaC | środowisko, k8s, Docker, Ansible, skalowanie | *uzupełnić* |
| CI/CD | repozytorium, obrazy, testy, wdrożenie, fallback, wersjonowanie | *uzupełnić* |
| Backup i odtwarzanie | zrzuty, trwały dysk, automatyczne odtwarzanie, strażnik | *uzupełnić* |
| SRE / Security | monitoring, diagnostyka, logowanie (Wazuh), certyfikaty, benchmark | *uzupełnić* |
