//! La règle du domaine public, la même pour tout ARTEON (`outils/`, l'application iOS, le site).

/// La dernière année d'une œuvre libre aux États-Unis.
pub const DERNIERE_ANNEE: i64 = 1930;
/// La dernière année de mort d'un artiste dont l'œuvre est libre en Europe.
pub const DERNIERE_MORT: i64 = 1955;

/// Les années à quatre chiffres d'un texte (« Dutch, 1606–1669 » → 1606, 1669).
pub fn annees(texte: &str) -> Vec<i64> {
    let octets = texte.as_bytes();
    let mut vues = Vec::new();
    let mut i = 0;
    while i < octets.len() {
        if octets[i].is_ascii_digit() {
            let debut = i;
            while i < octets.len() && octets[i].is_ascii_digit() {
                i += 1;
            }
            if i - debut == 4
                && let Ok(a) = texte[debut..i].parse::<i64>()
                && (1000..=2100).contains(&a)
            {
                vues.push(a);
            }
        } else {
            i += 1;
        }
    }
    vues
}

/// Libre en Europe comme aux États-Unis : œuvre d'avant 1931, artiste mort en 1955 ou avant
/// (quand on sait quand il est mort ; né après 1890 sans date de mort : refusé).
pub fn libre(date: &str, fin: Option<i64>, mort: Option<i64>, ne: Option<i64>) -> bool {
    if annees(date).into_iter().chain(fin).any(|a| a > DERNIERE_ANNEE) {
        return false;
    }
    match (mort, ne) {
        (Some(m), _) => m <= DERNIERE_MORT,
        (None, Some(n)) => n <= 1890,
        _ => true,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn la_regle_du_domaine_public() {
        assert!(libre("1888", Some(1888), Some(1890), Some(1853)));
        assert!(!libre("1937", Some(1937), Some(1940), None));
        assert!(!libre("1907", Some(1907), Some(1973), Some(1881)));
        assert!(!libre("1920", None, None, Some(1902)));
        // Les deux bornes sont comprises.
        assert!(libre("1930", Some(1930), Some(1955), None));
        assert!(!libre("1931", None, Some(1955), None));
        assert!(!libre("1930", None, Some(1956), None));
        assert_eq!(annees("Dutch, 1606–1669"), [1606, 1669]);
    }
}
