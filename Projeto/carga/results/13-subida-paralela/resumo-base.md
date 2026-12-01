<!-- gerado por carga/consumo/analisar-paralelo.py; mediana (mín–máx) de 2 reps (servicos) e 2 reps (monolito) -->

### Bloco inteiro de uma vez

| fase | T_wait (s) | T_pronto (s) | sequencial etapa 12 (s) | pico (núcleos) | pico VM (núcleos) | CPU-s até pronto | CPU-s etapa 12 | CPU-s da VM até pronto | anon repouso (MB) | anon etapa 12 (MB) | CPU ociosa (% núcleo) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| microsserviços | 34,6 (34,4–34,9) | 28,9 (28,7–29,1) | 62,6 | 13,9 (13,7–14,1) | 14,0 (13,8–14,2) | 136,3 (135,9–136,6) | 103,3 | 167,8 (167,3–168,4) | 2.874 (2.851–2.897) | 2.966 | 62,5 (62,3–62,6) |
| monólito | 12,8 (12,8–12,8) | 16,2 (16,1–16,3) | 24,5 | 5,7 (5,6–5,7) | 6,1 (6,0–6,2) | 30,5 (30,4–30,7) | 29,1 | 38,7 (38,7–38,7) | 789 (766–812) | 774 | 5,8 (5,6–6,0) |

Razão microsserviços ÷ monólito: T_pronto 1,79×, CPU-s 4,46×.

### +1 de cada serviço de uma vez

| fase | T_wait (s) | T_pronto (s) | sequencial etapa 12 (s) | pico (núcleos) | pico VM (núcleos) | CPU-s até pronto | CPU-s etapa 12 | CPU-s da VM até pronto | anon repouso (MB) | anon etapa 12 (MB) | CPU ociosa (% núcleo) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| microsserviços | 17,6 (17,5–17,7) | 17,0 (16,9–17,0) | 26,1 | 13,8 (13,2–14,4) | 14,1 (13,6–14,6) | 99,6 (95,0–104,2) | 74,4 | 126,7 (122,3–131,2) | 4.949 (4.896–5.001) | 5.303 | 81,6 (80,4–82,8) |
| monólito | 1,2 (1,2–1,2) | 4,5 (4,4–4,6) | 4,7 | 5,6 (5,4–5,8) | 6,3 (6,0–6,6) | 18,1 (17,1–19,1) | 16,8 | 21,6 (20,5–22,7) | 1.246 (1.179–1.314) | 1.216 | 7,7 (7,7–7,8) |

Razão microsserviços ÷ monólito: T_pronto 3,79×, CPU-s 5,51×.

### Por Java: JVM start e CPU de boot, sequencial (etapa 12) × paralelo

| fase | etapa | serviço | JVM start 12 (s) | JVM start paralelo (s) | fator | CPU boot 12 (CPU-s) | CPU boot paralelo (CPU-s) | pronto paralelo (s, desde o t0) |
|---|---|---|---:|---:|---:|---:|---:|---:|
| microsserviços | bloco | admission | 2,73 | 3,18 | 1,17× | 12,2 | 14,4 | 28,9 (28,7–29,1) |
| microsserviços | bloco | backend | 3,54 | 4,11 | 1,16× | 15,9 | 18,9 | 28,9 (28,6–29,1) |
| microsserviços | bloco | catalog | 2,08 | 3,92 | 1,89× | 10,6 | 15,7 | 17,7 (17,5–18,0) |
| microsserviços | bloco | identity | 3,00 | 4,79 | 1,60× | 13,7 | 17,0 | 22,8 (22,7–22,9) |
| microsserviços | bloco | notification | 1,86 | 3,06 | 1,64× | 6,4 | 9,2 | 17,6 (17,1–18,2) |
| microsserviços | bloco | reservation | 2,68 | 2,52 | 0,94× | 13,5 | 12,5 | 23,1 (22,9–23,4) |
| microsserviços | bloco | stock | 2,20 | 3,94 | 1,79× | 10,9 | 15,2 | 17,5 (17,3–17,7) |
| microsserviços | mais1 | admission | 2,81 | 3,37 | 1,20× | 13,3 | 14,7 | 16,8 (16,6–17,0) |
| microsserviços | mais1 | backend | 3,60 | 4,28 | 1,19× | 17,3 | 20,4 | 17,0 (16,9–17,0) |
| microsserviços | mais1 | catalog | 2,35 | 4,64 | 1,98× | 12,2 | 16,8 | 8,5 (5,8–11,2) |
| microsserviços | mais1 | identity | 2,62 | 5,10 | 1,95× | 12,7 | 17,3 | 10,9 (10,9–10,9) |
| microsserviços | mais1 | notification | 1,63 | 3,30 | 2,02× | 6,6 | 9,8 | 6,2 (6,1–6,3) |
| microsserviços | mais1 | reservation | 2,66 | 5,13 | 1,93× | 12,3 | 17,7 | 11,2 (11,1–11,3) |
| monólito | bloco | backend | 3,83 | 3,79 | 0,99× | 16,3 | 17,6 | 16,2 (16,1–16,3) |
| monólito | mais1 | backend | 3,69 | 3,70 | 1,01× | 16,8 | 18,1 | 4,5 (4,4–4,6) |

### Linha do tempo do bloco, microsserviços (rep típica: servicos-rep1)

| container | start (s) | Started no log (s) | healthy (s) | pronto (s) |
|---|---:|---:|---:|---:|
| mailpit | 1,0 | – | 2,0 | 2,0 |
| redpanda | 1,1 | – | 6,2 | 6,2 |
| redis | 1,2 | – | 6,2 | 6,2 |
| db | 1,4 | – | 6,4 | 6,4 |
| rabbitmq | 1,5 | – | 7,1 | 7,1 |
| supabase-pooler | 7,1 | – | 12,1 | 12,1 |
| stock | 12,7 | 17,1 | 17,7 | 17,7 |
| identity | 12,8 | 18,1 | 22,9 | 22,9 |
| catalog | 13,0 | 17,5 | 18,0 | 18,0 |
| notification | 13,1 | 16,8 | 18,2 | 18,2 |
| reservation | 18,3 | 21,2 | 23,4 | 23,4 |
| backend | 24,0 | 28,4 | 29,1 | 29,1 |
| admission | 24,1 | 27,6 | 29,1 | 29,1 |
| frontend | 29,6 | – | 34,5 | 34,5 |

### Linha do tempo do bloco, monólito (rep típica: monolito-rep2)

| container | start (s) | Started no log (s) | healthy (s) | pronto (s) |
|---|---:|---:|---:|---:|
| redpanda | 0,7 | – | 5,7 | 5,7 |
| db | 0,9 | – | 5,9 | 5,9 |
| supabase-pooler | 6,5 | – | 11,5 | 11,5 |
| backend | 12,1 | 16,3 | – | 16,3 |

RestartCount somado em todos os containers das reps válidas: 0.
Sanidade H4 (microsserviços): anon do bloco em repouso 2.874 MB × 2.966 MB na etapa 12 (-3,1%).
Sanidade H4 (monólito): anon do bloco em repouso 789 MB × 774 MB na etapa 12 (2,0%).
