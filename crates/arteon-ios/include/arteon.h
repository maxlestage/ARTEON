// Le moteur d'ARTEON 2.0, vu de Swift. Toutes les fonctions s'appellent depuis un seul et même fil.
#ifndef ARTEON_H
#define ARTEON_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct ArteonVisite ArteonVisite;

// Ce que demande le visiteur depuis la dernière image.
typedef struct {
    bool libre;     // visite libre, sinon guidée
    bool pause;     // la visite guidée s'arrête où elle est
    bool court;
    bool attend;    // la visite guidée ne quitte pas l'œuvre où elle s'arrête
    int32_t saut;   // combien d'œuvres plus loin, ou en arrière
    float avance;   // de -1 à 1
    float cote;     // de -1 à 1, vers la droite
    float tourne;   // en radians, vers la droite
    float penche;   // en radians, vers le bas
} ArteonGestes;

// Entre dans le musée décrit par musee.json (`musee`, `musee_taille` octets), dessiné sur `couche`, un
// CAMetalLayer qui doit vivre plus longtemps que la visite. Rend NULL en cas d'erreur, et écrit alors
// pourquoi dans `erreur` (UTF-8, terminé par un zéro, `erreur_taille` octets au plus ; NULL permis).
ArteonVisite *arteon_ouvrir(void *couche, uint32_t largeur, uint32_t hauteur, const uint8_t *musee,
                            size_t musee_taille, char *erreur, size_t erreur_taille);
void arteon_fermer(ArteonVisite *visite);

// Une image de plus, `dt` secondes après la précédente. Rend le rang de l'œuvre regardée (les tableaux,
// puis les sculptures), -1 s'il n'y en a pas, ou -2 si le moteur est en panne : la visite ne fera plus
// rien, il reste à la fermer. `arteon_panne` écrit alors pourquoi (UTF-8, terminé par un zéro).
int32_t arteon_avancer(ArteonVisite *visite, float dt, const ArteonGestes *gestes);
void arteon_panne(const ArteonVisite *visite, char *texte, size_t taille);

void arteon_taille(ArteonVisite *visite, uint32_t largeur, uint32_t hauteur);
// La part de l'image (de 0 à 1) que l'interface couvre en haut et en bas.
void arteon_bandes(ArteonVisite *visite, float haut, float bas);
void arteon_aller(ArteonVisite *visite, uint32_t oeuvre);
// Écrit dans `place` trois nombres : où est le visiteur sur le plan, en mètres (x vers l'est, z vers le
// sud), et son cap en radians, tel qu'il regarde vers (sin, cos). Rend false, sans rien écrire, si la
// visite est en panne.
bool arteon_place(ArteonVisite *visite, float *place);

// Ajoute une aile au musée, où sont accrochées `oeuvres` (`taille` octets de JSON) à la suite de ses
// tableaux : [{"slug", "titre", "artiste", "annee", "image", "proportions"}], où `proportions` est la
// largeur divisée par la hauteur. Le visiteur reste où il est ; les sculptures gardent leur numéro pour
// `arteon_sculpture`, mais leur rang d'œuvre suit celui des nouveaux tableaux. Rend false, et rien ne
// change, s'il n'y a rien à accrocher ou aucun mur libre.
bool arteon_agrandir(ArteonVisite *visite, const uint8_t *oeuvres, size_t taille);

// Les images arrivent quand elles veulent : RGBA, quatre octets par point, largeur × hauteur × 4 octets.
// Un cartel a les proportions 8 × 5.
void arteon_image(ArteonVisite *visite, uint32_t tableau, uint32_t largeur, uint32_t hauteur, const uint8_t *rgba);
void arteon_cartel(ArteonVisite *visite, uint32_t tableau, uint32_t largeur, uint32_t hauteur, const uint8_t *rgba);
// Le maillage d'une sculpture ; rend false s'il est illisible.
bool arteon_sculpture(ArteonVisite *visite, uint32_t sculpture, const uint8_t *octets, size_t taille);

#endif
