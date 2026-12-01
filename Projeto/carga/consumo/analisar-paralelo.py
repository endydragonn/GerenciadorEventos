"""Resume a etapa 13 (carga/consumo/medir-subida-paralela.sh) em tabelas Markdown, ao lado da etapa 12.

    python carga/consumo/analisar-paralelo.py <brutos da 13> <brutos da 12>  > resumo.md

Lê <brutos>/<fase>-rep<N>/ (a rep 0 é aquecimento e fica de fora; descartados/ também) e grava, na mesma pasta de brutos,
curva-cpu-<fase>-<etapa>.csv (núcleos × s, mediana das reps) e linha-do-tempo-<fase>.csv (start/healthy/Started por container
na rep típica), que são os dados dos gráficos.

Convenções (as mesmas do analisar-consumo.py): mailpit e frontend ficam fora dos totais; os one-shots (*-seek) também.
- pronto de um container: o 1º `health_status: healthy` (docker events); sem healthcheck, o "Started" do log (Java) ou o start.
- T_wait: relógio de parede do host em volta do `up --wait` (inclui o frontend). T_pronto: o último pronto do conjunto dos
  totais, no relógio da VM, a partir do t0 (= t0 do host + offset VM−host medido antes do up).
- CPU: soma dos usage_usec dos containers do conjunto. Pico = maior média móvel de 1 s (2 intervalos de 0,5 s), em núcleos.
  CPU-s até pronto = consumo entre t0 e T_pronto. VM = cgroup raiz (inclui dockerd e tudo fora dos containers).
- CPU de boot por container = usage_usec no "Started" (Java) ou no pronto (infra), como o cpu_boot_s da etapa 12.
"""
import csv, glob, importlib.util, os, re, statistics, sys
from datetime import datetime

FORA = {"mailpit", "frontend"}
JAVA = {"identity", "catalog", "stock", "reservation", "admission", "notification", "backend"}
STARTED = re.compile(r"Started \w+ in ([0-9.]+) seconds")


def f(x, n=0):
    return "–" if x is None else f"{x:,.{n}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def med(v):
    v = [x for x in v if x is not None]
    return statistics.median(v) if v else None


def faixa(v, n=1):
    v = [x for x in v if x is not None]
    return f"{f(med(v), n)} ({f(min(v), n)}–{f(max(v), n)})" if v else "–"


def ts_log(linha):  # 2026-11-30T22:01:02.123456789Z ... -> epoch s
    s = linha.split(" ", 1)[0]
    base, frac = (s.rstrip("Z").split(".") + ["0"])[:2]
    return datetime.fromisoformat(base + "+00:00").timestamp() + float("0." + frac)


def omitido(svc):
    return svc in FORA or svc.endswith("-seek")


def ler_rep(d):
    r = {"dir": d}
    with open(os.path.join(d, "tempos.csv"), newline="") as fh:
        r["tempos"] = {l["etapa"]: l for l in csv.DictReader(fh)}
    with open(os.path.join(d, "containers.csv"), newline="") as fh:
        r["cont"] = {l["id"]: l for l in csv.DictReader(fh)}
    nome = {c["nome"]: c for c in r["cont"].values()}
    for c in r["cont"].values():
        c["etapa"] = "mais1" if re.search(r"-2$", c["nome"]) else "bloco"
        c.update(start=None, healthy=None, started=None, jvm=None)
    with open(os.path.join(d, "eventos.csv"), newline="") as fh:
        for t, n, a in csv.reader(fh):
            c = nome.get(n)
            if not c:
                continue
            t = int(t) / 1e9
            if a == "start" and c["start"] is None:
                c["start"] = t
            elif a == "health_status: healthy" and c["healthy"] is None:
                c["healthy"] = t
    for c in r["cont"].values():
        p = os.path.join(d, "logs", c["nome"] + ".log")
        if c["servico"] in JAVA and os.path.exists(p):
            with open(p, encoding="utf-8", errors="replace") as fh:
                for l in fh:
                    m = STARTED.search(l)
                    if m:
                        c["started"], c["jvm"] = ts_log(l), float(m.group(1))
                        break
        c["pronto"] = c["healthy"] or c["started"] or c["start"]
    r["serie"] = {}
    for et in ("bloco", "mais1"):
        s = {}
        with open(os.path.join(d, f"serie-{et}.csv"), newline="") as fh:
            for t, i, u in csv.reader(fh):
                s.setdefault(float(t), {})[i] = int(u)
        r["serie"][et] = sorted(s.items())
    with open(os.path.join(d, "repouso.csv"), newline="") as fh:
        r["repouso"] = list(csv.DictReader(fh))
    return r


def t0_vm(r, et):
    t = r["tempos"][et]
    return float(t["t0_host"]) + float(t["offset_vm_s"])


def usage_em(serie, ids, t):
    """Soma do usage_usec (s) dos ids no 1º tick >= t (o contador de um container ainda inexistente vale 0)."""
    for tt, v in serie:
        if tt >= t:
            return sum(v.get(i, 0) for i in ids) / 1e6
    return sum(serie[-1][1].get(i, 0) for i in ids) / 1e6


def nucleos(serie, ids, t0):
    """[(s desde t0, núcleos)] por intervalo; ids=None = ROOT."""
    out = []
    for (ta, va), (tb, vb) in zip(serie, serie[1:]):
        if ids is None:
            ua, ub = va.get("ROOT", 0), vb.get("ROOT", 0)
        else:  # quem nasceu no intervalo entra com 0 no tick anterior (o contador começa em 0)
            ua = sum(va.get(i, 0) for i in ids if i in vb)
            ub = sum(vb.get(i, 0) for i in ids if i in vb)
        out.append((tb - t0, (ub - ua) / 1e6 / (tb - ta)))
    return out


def medir_etapa(r, et):
    t0 = t0_vm(r, et)
    novos = [c for c in r["cont"].values() if c["etapa"] == et]
    conj = [c for c in novos if not omitido(c["servico"])]
    ids = [c["id"] for c in conj]
    serie = r["serie"][et]
    tp = max(c["pronto"] for c in conj) - t0
    nuc = nucleos(serie, ids, t0)
    pico = max((a + b) / 2 for (_, a), (_, b) in zip(nuc, nuc[1:])) if len(nuc) > 1 else None
    nvm = nucleos(serie, None, t0)
    pico_vm = max((a + b) / 2 for (_, a), (_, b) in zip(nvm, nvm[1:])) if len(nvm) > 1 else None
    cpu_s = usage_em(serie, ids, t0 + tp) - usage_em(serie, ids, t0)
    vm_s = (usage_em_root(serie, t0 + tp) - usage_em_root(serie, t0))
    por = {}
    for c in novos:
        if c["servico"].endswith("-seek"):
            continue
        tb = c["started"] or c["pronto"]  # Java: no "Started", como o cpu_boot_s da etapa 12
        boot = usage_em(serie, [c["id"]], tb) if tb else None
        por[c["servico"]] = {"jvm": c["jvm"], "pronto": c["pronto"] - t0 if c["pronto"] else None, "boot": boot,
                             "start": c["start"] - t0 if c["start"] else None,
                             "healthy": c["healthy"] - t0 if c["healthy"] else None,
                             "started": c["started"] - t0 if c["started"] else None}
    return {"t_wait": float(r["tempos"][et]["t_wait_s"]), "t_pronto": tp, "pico": pico, "pico_vm": pico_vm,
            "cpu_s": cpu_s, "vm_s": vm_s, "media": cpu_s / tp if tp else None, "por": por, "nuc": nuc}


def usage_em_root(serie, t):
    for tt, v in serie:
        if tt >= t:
            return v.get("ROOT", 0) / 1e6
    return serie[-1][1].get("ROOT", 0) / 1e6


def repouso(r, rot):
    ls = [l for l in r["repouso"] if l["rotulo"] == rot]
    soma = lambda c: sum(float(l[c] or 0) for l in ls if l["servico"] not in FORA and l["servico"] != "VM")
    vm = next((float(l["mem_mb"]) for l in ls if l["servico"] == "VM"), None)
    return {"anon": soma("anon_mb"), "mem": soma("mem_mb"), "cpu": soma("cpu_ocioso_pct"), "vm": vm}


def carregar_12(pasta):
    spec = importlib.util.spec_from_file_location("ac", os.path.join(os.path.dirname(__file__), "analisar-consumo.py"))
    ac = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ac)
    out = {}
    for fase in ("servicos", "monolito"):
        rots, _ = ac.resumo(ac.ler(pasta, fase))
        b = ac.bloco(rots, "backend")
        rep = {r: d["m"] for r, d in rots.items()}
        mais1 = [d["m"] for r, d in rots.items() if r.endswith("+1")]
        out[fase] = {"bloco": b, "por": rep,
                     "mais1_boot": sum(m["cpu_boot_s"] or 0 for m in mais1),
                     "mais1_t": sum(m["t_pronto_s"] or 0 for m in mais1),
                     "mais1_anon": sum(m["d_anon_mb"] or 0 for m in mais1)}
    return out


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    pasta, pasta12 = sys.argv[1], sys.argv[2]
    e12 = carregar_12(pasta12)
    dados = {}
    for fase in ("servicos", "monolito"):
        reps = [d for d in sorted(glob.glob(os.path.join(pasta, f"{fase}-rep*"))) if os.path.isdir(d) and not d.endswith("-rep0")]
        dados[fase] = [(ler_rep(d), d) for d in reps]
    nomes = {"servicos": "microsserviços", "monolito": "monólito"}
    n = {fz: len(v) for fz, v in dados.items()}
    print(f"<!-- gerado por carga/consumo/analisar-paralelo.py; mediana (mín–máx) de {n['servicos']} reps (servicos) e {n['monolito']} reps (monolito) -->")

    res = {fz: {et: [medir_etapa(r, et) for r, _ in v] for et in ("bloco", "mais1")} for fz, v in dados.items()}
    rep = {fz: {et: [repouso(r, et) for r, _ in v] for et in ("bloco", "mais1")} for fz, v in dados.items()}
    restarts = sum(int(c["restarts"]) for v in dados.values() for r, _ in v for c in r["cont"].values())

    for et, titulo in (("bloco", "Bloco inteiro de uma vez"), ("mais1", "+1 de cada serviço de uma vez")):
        print(f"\n### {titulo}\n")
        print("| fase | T_wait (s) | T_pronto (s) | sequencial etapa 12 (s) | pico (núcleos) | pico VM (núcleos) | CPU-s até pronto | CPU-s etapa 12 | CPU-s da VM até pronto | anon repouso (MB) | anon etapa 12 (MB) | CPU ociosa (% núcleo) |")
        print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
        for fz in ("servicos", "monolito"):
            m, rp, b12 = res[fz][et], rep[fz][et], e12[fz]
            seq = b12["bloco"]["t"] if et == "bloco" else b12["mais1_t"]
            boot12 = b12["bloco"]["boot"] if et == "bloco" else b12["mais1_boot"]
            anon12 = b12["bloco"]["anon"] if et == "bloco" else b12["bloco"]["anon"] + b12["mais1_anon"]
            print(f"| {nomes[fz]} | {faixa([x['t_wait'] for x in m])} | {faixa([x['t_pronto'] for x in m])} | {f(seq,1)} | "
                  f"{faixa([x['pico'] for x in m])} | {faixa([x['pico_vm'] for x in m])} | {faixa([x['cpu_s'] for x in m])} | {f(boot12,1)} | "
                  f"{faixa([x['vm_s'] for x in m])} | {faixa([x['anon'] for x in rp], 0)} | {f(anon12)} | {faixa([x['cpu'] for x in rp])} |")
        a = {fz: med([x["t_pronto"] for x in res[fz][et]]) for fz in res}
        c = {fz: med([x["cpu_s"] for x in res[fz][et]]) for fz in res}
        if all(a.values()) and all(c.values()):
            print(f"\nRazão microsserviços ÷ monólito: T_pronto {f(a['servicos']/a['monolito'],2)}×, CPU-s {f(c['servicos']/c['monolito'],2)}×.")

    print("\n### Por Java: JVM start e CPU de boot, sequencial (etapa 12) × paralelo\n")
    print("| fase | etapa | serviço | JVM start 12 (s) | JVM start paralelo (s) | fator | CPU boot 12 (CPU-s) | CPU boot paralelo (CPU-s) | pronto paralelo (s, desde o t0) |")
    print("|---|---|---|---:|---:|---:|---:|---:|---:|")
    for fz in ("servicos", "monolito"):
        for et in ("bloco", "mais1"):
            svcs = sorted({s for x in res[fz][et] for s in x["por"] if s in JAVA})
            for s in svcs:
                j = med([x["por"].get(s, {}).get("jvm") for x in res[fz][et]])
                bo = med([x["por"].get(s, {}).get("boot") for x in res[fz][et]])
                pr = faixa([x["por"].get(s, {}).get("pronto") for x in res[fz][et]])
                m12 = e12[fz]["por"].get(s if et == "bloco" else s + "+1", {})
                j12, b12 = m12.get("jvm_start_s"), m12.get("cpu_boot_s")
                print(f"| {nomes[fz]} | {et} | {s} | {f(j12,2)} | {f(j,2)} | {f(j/j12,2) if j and j12 else '–'}× | {f(b12,1)} | {f(bo,1)} | {pr} |")

    for fz in ("servicos", "monolito"):  # rep típica = mediana do T_pronto do bloco; dados do gráfico de barras
        if not dados[fz]:
            continue
        tps = [x["t_pronto"] for x in res[fz]["bloco"]]
        k = sorted(range(len(tps)), key=lambda i: tps[i])[len(tps) // 2]
        r, d = dados[fz][k]
        print(f"\n### Linha do tempo do bloco, {nomes[fz]} (rep típica: {os.path.basename(d)})\n")
        print("| container | start (s) | Started no log (s) | healthy (s) | pronto (s) |")
        print("|---|---:|---:|---:|---:|")
        linhas = sorted(res[fz]["bloco"][k]["por"].items(), key=lambda kv: kv[1]["start"] or 0)
        with open(os.path.join(pasta, f"linha-do-tempo-{fz}.csv"), "w", newline="") as fh:
            w = csv.writer(fh)
            w.writerow(["servico", "start_s", "started_s", "healthy_s", "pronto_s"])
            for s, v in linhas:
                w.writerow([s] + [f"{v[c]:.3f}" if v[c] is not None else "" for c in ("start", "started", "healthy", "pronto")])
                print(f"| {s} | {f(v['start'],1)} | {f(v['started'],1)} | {f(v['healthy'],1)} | {f(v['pronto'],1)} |")
        for et in ("bloco", "mais1"):  # curva de CPU: mediana das reps em degraus de 0,5 s
            bins = {}
            for x in res[fz][et]:
                for t, c in x["nuc"]:
                    bins.setdefault(round(t * 2) / 2, []).append(c)
            with open(os.path.join(pasta, f"curva-cpu-{fz}-{et}.csv"), "w", newline="") as fh:
                w = csv.writer(fh)
                w.writerow(["s_desde_t0", "nucleos_mediana", "reps"])
                for t in sorted(bins):
                    w.writerow([t, f"{statistics.median(bins[t]):.2f}", len(bins[t])])

    print(f"\nRestartCount somado em todos os containers das reps válidas: {restarts}.")
    for fz in ("servicos", "monolito"):
        b12 = e12[fz]["bloco"]["anon"]
        a = med([x["anon"] for x in rep[fz]["bloco"]])
        if a:
            print(f"Sanidade H4 ({nomes[fz]}): anon do bloco em repouso {f(a)} MB × {f(b12)} MB na etapa 12 ({f(100*(a/b12-1),1)}%).")


if __name__ == "__main__":
    main()
