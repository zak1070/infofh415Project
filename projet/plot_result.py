import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns

# Configuration visuelle pour le rapport LaTeX
sns.set_theme(style="whitegrid")
df = pd.read_csv("summary_queries.csv")

# Ordre d'échelle pour l'axe X
scale_order = ["1k", "10k", "100k", "1m"]
df["scale"] = pd.Categorical(df["scale"], categories=scale_order, ordered=True)

query_types = df["query_type"].unique()

for q in query_types:
    plt.figure(figsize=(8, 5))
    subset = df[df["query_type"] == q]
    
    ax = sns.lineplot(
        data=subset, 
        x="scale", 
        y="avg_time_ms", 
        hue="db", 
        marker="o", 
        linewidth=2.5
    )
    
    plt.title(f"Benchmark Performance: {q}", fontsize=14, fontweight="bold")
    plt.xlabel("Data Scale (Objects)", fontsize=12)
    plt.ylabel("Execution Time (ms)", fontsize=12)
    plt.grid(True, which="both", ls="--")
    plt.tight_layout()
    
    filename = f"plot_{q}.png"
    plt.savefig(filename, dpi=300)
    plt.close()
    print(f"Graphique généré : {filename}")