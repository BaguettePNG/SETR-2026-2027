# TP1 — Quantification & Déploiement Embarqué (Partie A & Partie B)

## 1. Contexte

Dans les systèmes embarqués modernes (vision par ordinateur, détection, classification temps réel sur cible contrainte), l'exécution de réseaux de neurones profonds entraînés en flottant 32 bits (`FP32`) se heurte rapidement aux limites de mémoire, de bande passante, de latence et de consommation énergétique.

Le **TP1** est structuré en deux parties complémentaires afin de relier la théorie de la quantification à la mesure matérielle réelle :
* **Partie A** : compréhension et mise en œuvre de la quantification, de la *Post-Training Quantization* (PTQ) avec **LiteRT** jusqu'à la *Quantization-Aware Training* (QAT) avec **TF-MOT**, avec validation de la précision et de l'empreinte mémoire.
* **Partie B** : déploiement et évaluation des modèles sur **Jetson Orin Nano**, en analysant les performances concrètes en **latence** et en **énergie**.

---

## 2. Introduction

Quantifier un modèle consiste à réduire la précision numérique des paramètres (poids, biais) et/ou des activations (par exemple de `FP32` vers `FP16` ou `INT8`) afin d'alléger son empreinte mémoire et d'accélérer les calculs, tout en cherchant à préserver l'exactitude prédictive.

Ce document présente les **2 parties du TP1** (Partie A et Partie B) sous forme structurée et exploitable directement en Markdown, en mettant en évidence les concepts clés, les choix méthodologiques et les points de vigilance pour chaque partie.

---

## 3. Description des 2 TP (Partie A & Partie B)

### TP1 — Partie A : de la PTQ à la QAT (LiteRT & TF-MOT)

* **Fondamentaux mathématiques de la quantification affine**
  * Passage d'une valeur réelle $x$ (`FP32`) à un entier $x_q$ sur $b$ bits et reconstruction $\hat{x}$ via le pas (scale) $s$, le point zéro (zero-point) $z$, l'arrondi ($\mathrm{round}$) et la saturation ($\mathrm{clamp}$)
  * Comparaison **symétrique** ($z = 0$, plage centrée sur $0$, adaptée aux poids) vs **asymétrique** (plage $[\beta, \alpha]$ avec décalage $z$, adaptée aux activations type post-ReLU)
  * Analyse des erreurs d'arrondi (variance $s^2/12$ pour un bruit uniforme sur $[-s/2, +s/2]$) et de saturation hors bornes, ainsi que la loi d'environ $6\text{ dB}$ de gain de SQNR par bit ajouté
* **Choix de la plage $[\beta, \alpha]$, granularité et mémoire**
  * Compromis entre **Min-Max** (zéro saturation mais sensible aux *outliers*) et **écrêtage** (centiles, MSE, entropie/KL) pour améliorer la résolution sur les valeurs fréquentes
  * Granularité **per-tensor** vs **per-channel** (par filtre/canal, standard en `INT8` sur les poids)
  * Estimation de la taille mémoire ($\approx 4N$ octets en `FP32`, $\approx 2N$ en `FP16`, $\approx 1N$ en `INT8`) et rappel qu'un gain mémoire n'implique pas automatiquement un gain de vitesse ou d'énergie
* **PTQ avec LiteRT**
  * Quantification *a posteriori* d'un modèle `FP32` déjà entraîné sans ré-entraînement
  * Trois modes clés : **PTQ Float16 (`FP16`)**, **PTQ dynamique / hybride** (poids en `INT8`, activations quantifiées/déquantifiées dynamiquement) et **PTQ statique / entière (`INT8` complet)** calibrée sur un *representative dataset*
  * Rôle des **biais en `INT32`** dans l'inférence `INT8` complète pour absorber la dynamique des accumulations et respecter l'échelle produit $s_x \cdot s_w$
* **QAT avec TF-MOT**
  * Réduction de la perte de précision quand la PTQ `INT8` est insuffisante (réseaux compacts, faible bitwidth) en adaptant les poids pendant l'entraînement
  * Mécanisme **FakeQuant** en passe avant (quantification + déquantification en flottant) et **Straight-Through Estimator (STE)** en passe arrière (approximation de la dérivée de l'arrondi pour maintenir la propagation des gradients)
  * Vigilance sur l'environnement (`tf_keras` / Keras 2 avec `TF_USE_LEGACY_KERAS=1` lors de l'utilisation de `tensorflow-model-optimization`)

---

### TP1 — Partie B : déploiement sur Jetson Orin Nano (latence & énergie)

* **Transition vers l'exécution matérielle embarquée**
  * Réutilisation des modèles produits et validés en Partie A (`FP32`, `FP16`, `INT8` PTQ/QAT, formats d'export/runtime comme LiteRT, ONNX ou TensorRT)
  * Vérification systématique que la conversion ou la compilation moteur ne dégrade pas l'exactitude attendue
* **Mesure de la latence et du débit**
  * Évaluation du temps d'inférence (ms par image), du débit (FPS) et des percentiles (p50, p95, p99)
  * Réalisation d'une phase de *warm-up* préalable pour exclure l'initialisation, l'allocation mémoire ou la compilation du runtime
* **Mesure de la puissance et de l'énergie**
  * Suivi de la puissance (W) et calcul de l'énergie par inférence (mJ), en lien avec les profils d'alimentation/horloges du Jetson Orin Nano
* **Arbitrage multi-critères**
  * Mise en perspective du trio **exactitude / latence / énergie** afin de choisir la variante la plus pertinente pour la contrainte embarquée visée