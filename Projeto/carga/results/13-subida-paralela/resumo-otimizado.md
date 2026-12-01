<!-- gerado por carga/consumo/analisar-paralelo.py; mediana (mín–máx) de 5 reps (servicos) e 5 reps (monolito) -->

### Bloco inteiro de uma vez

| fase | T_wait (s) | T_pronto (s) | sequencial etapa 12 (s) | pico (núcleos) | pico VM (núcleos) | CPU-s até pronto | CPU-s etapa 12 | CPU-s da VM até pronto | anon repouso (MB) | anon etapa 12 (MB) | CPU ociosa (% núcleo) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| microsserviços | 21,2 (20,3–21,8) | 18,9 (18,0–19,5) | 62,6 | 14,9 (14,7–15,1) | 15,2 (14,9–15,5) | 150,4 (144,0–155,6) | 103,3 | 177,6 (170,5–182,9) | 2.755 (2.649–2.780) | 2.966 | 63,1 (61,7–65,0) |
| monólito | 7,8 (7,7–7,9) | 11,2 (11,0–11,3) | 24,5 | 5,2 (4,9–5,7) | 5,8 (5,4–6,3) | 29,8 (28,5–30,7) | 29,1 | 37,1 (35,9–38,6) | 779 (773–813) | 774 | 5,7 (5,5–5,9) |

Razão microsserviços ÷ monólito: T_pronto 1,69×, CPU-s 5,05×.

### +1 de cada serviço de uma vez

| fase | T_wait (s) | T_pronto (s) | sequencial etapa 12 (s) | pico (núcleos) | pico VM (núcleos) | CPU-s até pronto | CPU-s etapa 12 | CPU-s da VM até pronto | anon repouso (MB) | anon etapa 12 (MB) | CPU ociosa (% núcleo) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| microsserviços | 11,9 (10,9–12,4) | 11,4 (10,5–11,9) | 26,1 | 14,2 (13,9–14,9) | 15,3 (14,9–15,4) | 113,5 (109,0–117,9) | 74,4 | 133,2 (126,9–135,5) | 4.734 (4.639–4.836) | 5.303 | 79,5 (73,5–81,6) |
| monólito | 1,2 (1,2–1,2) | 4,5 (4,4–4,5) | 4,7 | 5,3 (5,1–5,8) | 5,9 (5,8–6,6) | 17,8 (17,1–18,0) | 16,8 | 21,2 (20,5–21,5) | 1.261 (1.210–1.272) | 1.216 | 8,0 (7,9–8,2) |

Razão microsserviços ÷ monólito: T_pronto 2,56×, CPU-s 6,38×.

### Por Java: JVM start e CPU de boot, sequencial (etapa 12) × paralelo

| fase | etapa | serviço | JVM start 12 (s) | JVM start paralelo (s) | fator | CPU boot 12 (CPU-s) | CPU boot paralelo (CPU-s) | pronto paralelo (s, desde o t0) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| microsserviços | bloco | admission | 2,73 | 3,41 | 1,25× | 12,2 | 14,7 | 8,3 (8,0–9,2) |
| microsserviços | bloco | backend | 3,54 | 8,40 | 2,38× | 15,9 | 23,3 | 18,9 (18,0–19,5) |
| microsserviços | bloco | catalog | 2,08 | 6,15 | 2,96× | 10,6 | 18,4 | 16,5 (15,5–17,6) |
| microsserviços | bloco | identity | 3,00 | 7,51 | 2,50× | 13,7 | 18,8 | 17,2 (15,8–18,4) |
| microsserviços | bloco | notification | 1,86 | 4,39 | 2,36× | 6,4 | 10,5 | 12,9 (11,8–14,5) |
| microsserviços | bloco | reservation | 2,68 | 7,01 | 2,61× | 13,5 | 20,5 | 16,7 (16,2–18,9) |
| microsserviços | bloco | stock | 2,20 | 6,20 | 2,82× | 10,9 | 17,1 | 16,5 (14,2–17,0) |
| microsserviços | mais1 | admission | 2,81 | 7,60 | 2,71× | 13,3 | 18,5 | 9,7 (9,2–10,0) |
| microsserviços | mais1 | backend | 3,60 | 8,85 | 2,46× | 17,3 | 24,2 | 11,4 (10,5–11,9) |
| microsserviços | mais1 | catalog | 2,35 | 6,83 | 2,91× | 12,2 | 17,0 | 9,3 (8,7–9,6) |
| microsserviços | mais1 | identity | 2,62 | 7,53 | 2,88× | 12,7 | 19,2 | 9,9 (9,1–11,1) |
| microsserviços | mais1 | notification | 1,63 | 4,59 | 2,81× | 6,6 | 10,8 | 6,6 (6,4–7,8) |
| microsserviços | mais1 | reservation | 2,66 | 7,65 | 2,87× | 12,3 | 20,8 | 10,0 (9,4–10,6) |
| monólito | bloco | backend | 3,83 | 3,87 | 1,01× | 16,3 | 16,9 | 11,2 (11,0–11,3) |
| monólito | mais1 | backend | 3,69 | 3,69 | 1,00× | 16,8 | 17,8 | 4,5 (4,4–4,5) |

### Linha do tempo do bloco, microsserviços (rep típica: servicos-rep4)

| container | start (s) | Started no log (s) | healthy (s) | pronto (s) |
|---|---:|---:|---:|---:|
| rabbitmq | 0,9 | – | 3,6 | 3,6 |
| redis | 1,1 | – | 2,1 | 2,1 |
| mailpit | 1,2 | – | 2,2 | 2,2 |
| db | 1,4 | – | 4,5 | 4,5 |
| redpanda | 1,5 | – | 2,5 | 2,5 |
| admission | 4,2 | 8,0 | 8,3 | 8,3 |
| supabase-pooler | 5,0 | – | 8,3 | 8,3 |
| notification | 8,7 | 13,3 | 12,9 | 12,9 |
| reservation | 8,8 | 16,5 | 16,2 | 16,2 |
| catalog | 9,0 | 15,9 | 16,4 | 16,4 |
| identity | 9,2 | 17,5 | 17,6 | 17,6 |
| backend | 9,3 | 18,2 | 18,9 | 18,9 |
| stock | 9,5 | 16,5 | 17,0 | 17,0 |
| frontend | 19,5 | – | 20,5 | 20,5 |

### Linha do tempo do bloco, monólito (rep típica: monolito-rep3)

| container | start (s) | Started no log (s) | healthy (s) | pronto (s) |
|---|---:|---:|---:|---:|
| db | 0,8 | – | 2,8 | 2,8 |
| redpanda | 0,9 | – | 1,9 | 1,9 |
| supabase-pooler | 3,4 | – | 6,5 | 6,5 |
| backend | 7,0 | 11,2 | – | 11,2 |

RestartCount somado em todos os containers das reps válidas: 0.
Sanidade H4 (microsserviços): anon do bloco em repouso 2.755 MB × 2.966 MB na etapa 12 (-7,1%).
Sanidade H4 (monólito): anon do bloco em repouso 779 MB × 774 MB na etapa 12 (0,7%).
