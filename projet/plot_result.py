import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns
import shutil

# Configuration visuelle pour le rapport LaTeX
sns.set_theme(style="whitegrid")
df = pd.read_csv("summary_queries_clean.csv")

scale_map = {"1k": 1000, "10k": 10000, "100k": 100000, "1m": 1000000}
df["scale_num"] = df["scale"].str.lower().map(scale_map)

query_types = df["query_type"].unique()
palette = {"PostgreSQL": "#1f77b4", "TimescaleDB": "#ff7f0e", "InfluxDB": "#2ca02c"}

for q in query_types:
    plt.figure(figsize=(8, 5))
    subset = df[df["query_type"] == q]
    
    for db in ["PostgreSQL", "TimescaleDB", "InfluxDB"]:
        db_sub = subset[subset["db"] == db].sort_values("scale_num")
        plt.errorbar(
            x=db_sub["scale_num"], 
            y=db_sub["avg_time_ms"], 
            yerr=db_sub["std_time_ms"],
            label=db,
            fmt='-o',
            color=palette.get(db),
            linewidth=2.2,
            capsize=4,
            capthick=1.5,
            markersize=6
        )
    
    plt.xscale('log')
    plt.yscale('log')
    plt.title(f"Benchmark Performance: {q} (Log-Log Scale, mean ± std)", fontsize=13, fontweight="bold")
    plt.xlabel("Data Scale (Total Rows / Objects)", fontsize=11)
    plt.ylabel("Execution Time (ms)", fontsize=11)
    plt.legend(title="Database Engine", fontsize=10, title_fontsize=10)
    plt.grid(True, which="both", ls="--", alpha=0.6)
    plt.tight_layout()
    
    filename = f"plot_{q}.png"
    plt.savefig(filename, dpi=300)
    plt.close()
    
    # Copier directement vers report/figures/
    shutil.copy(filename, f"../report/figures/{filename}")
    print(f"Graphique généré et copié : {filename}")

# Synchroniser summary_queries.csv
shutil.copy("summary_queries_clean.csv", "summary_queries.csv")
print("summary_queries.csv mis à jour avec succès.")
