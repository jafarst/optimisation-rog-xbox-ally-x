// Optimiseur Xbox Ally X - logique de mise à jour, sans interface (testable hors Windows).
// Source des mises à jour : fichier version.json du dossier OptimiseurPC du dépôt GitHub.
using System;
using System.Collections.Generic;
using System.IO;
using System.Net;
using System.Net.Cache;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace OptimiseurXboxAllyX
{
    [DataContract]
    public class FichierDistant
    {
        [DataMember(Name = "nom")] public string Nom;
        [DataMember(Name = "sha256")] public string Sha256;
        [DataMember(Name = "taille")] public long Taille;
    }

    [DataContract]
    public class LanceurDistant
    {
        [DataMember(Name = "version")] public string Version;
        [DataMember(Name = "nom")] public string Nom;
        [DataMember(Name = "sha256")] public string Sha256;
        [DataMember(Name = "taille")] public long Taille;
    }

    [DataContract]
    public class Manifeste
    {
        [DataMember(Name = "version")] public string Version;
        [DataMember(Name = "date")] public string Date;
        [DataMember(Name = "nouveautes")] public string[] Nouveautes;
        [DataMember(Name = "fichiers")] public FichierDistant[] Fichiers;
        [DataMember(Name = "lanceur")] public LanceurDistant Lanceur;
    }

    public class ResultatVerification
    {
        public bool Reussi;
        public string Erreur;
        public Manifeste Distant;
        public byte[] ManifesteBrut;
        public Version VersionLocale;      // null : script absent ou version illisible
        public Version VersionDistante;
        public Version VersionLanceurDistante;
        public bool AppliMaj;
        public bool LanceurMaj;
    }

    public enum EtatInstallation { Reussie, EchecRienModifie, EchecRestaurationIncomplete }

    public class ResultatInstallation
    {
        public EtatInstallation Etat;
        public string Erreur;
        public int FichiersRemplaces;
        public bool LanceurRemplace;
        public string ErreurLanceur;       // lanceur non remplacé alors qu'une version plus récente existe
    }

    public class MiseAJour
    {
        public const string NomScript = "OptimiseurPC.ps1";
        public const string NomManifeste = "version.json";
        public const string DossierSauvegarde = "ancienne_version";
        public const string DossierTemporaire = ".maj_en_cours";
        public const long TailleMax = 32L * 1024 * 1024;
        static readonly Regex NomValide = new Regex(@"^[A-Za-z0-9][A-Za-z0-9_.\-]{0,63}$");
        static readonly string[] ExtensionsAutorisees = { ".ps1", ".txt", ".bat", ".md" };

        readonly string adresseBase;
        readonly string dossier;
        readonly string cheminLanceur;
        readonly Version versionLanceur;

        public Action<string> Journal = delegate { };
        public int DelaiManifesteMs = 8000;
        public int DelaiFichierMs = 60000;

        public MiseAJour(string adresseBase, string dossier, string cheminLanceur, Version versionLanceur)
        {
            this.adresseBase = adresseBase.EndsWith("/") ? adresseBase : adresseBase + "/";
            this.dossier = dossier;
            this.cheminLanceur = cheminLanceur;
            this.versionLanceur = Normaliser(versionLanceur);
        }

        // ---------- Versions ----------
        public static Version Normaliser(Version v)
        {
            if (v == null) return null;
            return new Version(v.Major, v.Minor, Math.Max(v.Build, 0), Math.Max(v.Revision, 0));
        }

        // Affichage court : 1.4 ; 1.4.1 ; 1.4.1.2
        public static string Affiche(Version v)
        {
            if (v == null) return "?";
            if (v.Revision > 0) return v.ToString(4);
            if (v.Build > 0) return v.ToString(3);
            return v.ToString(2);
        }

        public static Version LireVersion(string texte)
        {
            Version v;
            if (!string.IsNullOrEmpty(texte) && Version.TryParse(texte.Trim(), out v)) return Normaliser(v);
            return null;
        }

        // Version installée : celle du script lui-même ($script:AppVersion), seule référence fiable
        public Version VersionLocale()
        {
            string script = Path.Combine(dossier, NomScript);
            if (!File.Exists(script)) return null;
            try
            {
                using (var lecteur = new StreamReader(script, Encoding.UTF8, true))
                {
                    var motif = new Regex(@"^\s*\$script:AppVersion\s*=\s*'([0-9][0-9.]*)'");
                    // Fichier lu en entier : la ligne de version suit le code C# des modules (au-delà de la ligne 1000)
                    string ligne;
                    while ((ligne = lecteur.ReadLine()) != null)
                    {
                        Match m = motif.Match(ligne);
                        if (m.Success) return LireVersion(m.Groups[1].Value);
                    }
                }
            }
            catch (Exception ex) { Journal("Lecture de la version locale impossible : " + ex.Message); }
            return null;
        }

        // ---------- Manifeste ----------
        public static Manifeste LireManifeste(byte[] brut)
        {
            int debut = (brut.Length >= 3 && brut[0] == 0xEF && brut[1] == 0xBB && brut[2] == 0xBF) ? 3 : 0;
            using (var flux = new MemoryStream(brut, debut, brut.Length - debut))
            {
                var lecteur = new DataContractJsonSerializer(typeof(Manifeste));
                return (Manifeste)lecteur.ReadObject(flux);
            }
        }

        static bool ShaValide(string s) { return s != null && Regex.IsMatch(s, "^[0-9A-Fa-f]{64}$"); }

        public static void ValiderManifeste(Manifeste m, string nomLanceurLocal)
        {
            if (m == null) throw new InvalidDataException("manifeste vide");
            if (LireVersion(m.Version) == null) throw new InvalidDataException("version illisible");
            if (m.Fichiers == null || m.Fichiers.Length == 0 || m.Fichiers.Length > 20) throw new InvalidDataException("liste de fichiers invalide");
            bool scriptPresent = false;
            var vus = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (FichierDistant f in m.Fichiers)
            {
                if (f == null || f.Nom == null || !NomValide.IsMatch(f.Nom)) throw new InvalidDataException("nom de fichier refusé");
                if (Array.IndexOf(ExtensionsAutorisees, Path.GetExtension(f.Nom).ToLowerInvariant()) < 0) throw new InvalidDataException("type de fichier refusé : " + f.Nom);
                if (!vus.Add(f.Nom)) throw new InvalidDataException("fichier en double : " + f.Nom);
                if (!ShaValide(f.Sha256)) throw new InvalidDataException("empreinte invalide : " + f.Nom);
                if (f.Taille <= 0 || f.Taille > TailleMax) throw new InvalidDataException("taille invalide : " + f.Nom);
                if (string.Equals(f.Nom, NomScript, StringComparison.OrdinalIgnoreCase)) scriptPresent = true;
            }
            if (!scriptPresent) throw new InvalidDataException(NomScript + " absent du manifeste");
            if (m.Lanceur != null)
            {
                LanceurDistant l = m.Lanceur;
                if (LireVersion(l.Version) == null) throw new InvalidDataException("version du lanceur illisible");
                if (l.Nom == null || !NomValide.IsMatch(l.Nom) || !l.Nom.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("nom du lanceur refusé");
                if (!ShaValide(l.Sha256)) throw new InvalidDataException("empreinte du lanceur invalide");
                if (l.Taille <= 0 || l.Taille > TailleMax) throw new InvalidDataException("taille du lanceur invalide");
            }
        }

        // ---------- Réseau ----------
        string Adresse(string nom)
        {
            string url = adresseBase + Uri.EscapeDataString(nom);
            // Paramètre unique : évite une copie périmée dans les caches intermédiaires
            if (url.StartsWith("http", StringComparison.OrdinalIgnoreCase)) url += "?t=" + DateTime.UtcNow.Ticks.ToString();
            return url;
        }

        byte[] Telecharger(string url, int delaiMs, long tailleMax)
        {
            WebRequest requete = WebRequest.Create(url);
            requete.Timeout = delaiMs;
            try { requete.CachePolicy = new RequestCachePolicy(RequestCacheLevel.NoCacheNoStore); } catch (Exception) { }
            var http = requete as HttpWebRequest;
            if (http != null)
            {
                http.ReadWriteTimeout = delaiMs;
                http.UserAgent = "OptimiseurXboxAllyX/" + Affiche(versionLanceur);
                http.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            }
            using (WebResponse reponse = requete.GetResponse())
            {
                if (reponse.ContentLength > tailleMax) throw new InvalidDataException("fichier trop volumineux");
                using (Stream flux = reponse.GetResponseStream())
                using (var memoire = new MemoryStream())
                {
                    var tampon = new byte[65536];
                    int lus;
                    while ((lus = flux.Read(tampon, 0, tampon.Length)) > 0)
                    {
                        memoire.Write(tampon, 0, lus);
                        if (memoire.Length > tailleMax) throw new InvalidDataException("fichier trop volumineux");
                    }
                    return memoire.ToArray();
                }
            }
        }

        // ---------- Empreintes ----------
        public static string Sha256(byte[] donnees)
        {
            using (SHA256 h = SHA256.Create()) return Hex(h.ComputeHash(donnees));
        }

        public static string Sha256Fichier(string chemin)
        {
            using (SHA256 h = SHA256.Create())
            using (FileStream flux = new FileStream(chemin, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                return Hex(h.ComputeHash(flux));
        }

        static string Hex(byte[] o)
        {
            var sb = new StringBuilder(o.Length * 2);
            foreach (byte b in o) sb.Append(b.ToString("x2"));
            return sb.ToString();
        }

        // ---------- Recherche ----------
        public ResultatVerification Verifier()
        {
            var r = new ResultatVerification();
            try
            {
                r.VersionLocale = VersionLocale();
                byte[] brut = Telecharger(Adresse(NomManifeste), DelaiManifesteMs, 1024 * 1024);
                Manifeste m = LireManifeste(brut);
                ValiderManifeste(m, Path.GetFileName(cheminLanceur));
                r.Distant = m;
                r.ManifesteBrut = brut;
                r.VersionDistante = LireVersion(m.Version);
                r.AppliMaj = (r.VersionLocale == null) || (r.VersionDistante > r.VersionLocale);
                if (m.Lanceur != null)
                {
                    r.VersionLanceurDistante = LireVersion(m.Lanceur.Version);
                    r.LanceurMaj = r.VersionLanceurDistante > versionLanceur;
                }
                r.Reussi = true;
                Journal(string.Format("Version installée : {0} ; version publiée : {1} ; lanceur : {2} / {3}",
                    r.VersionLocale == null ? "aucune" : Affiche(r.VersionLocale), Affiche(r.VersionDistante),
                    Affiche(versionLanceur), r.VersionLanceurDistante == null ? "-" : Affiche(r.VersionLanceurDistante)));
            }
            catch (Exception ex)
            {
                r.Reussi = false;
                r.Erreur = ex.Message;
            }
            return r;
        }

        // ---------- Installation ----------
        // Tout est téléchargé et vérifié (taille, SHA-256) avant de toucher au moindre fichier ;
        // les fichiers remplacés sont copiés dans « ancienne_version » ; en cas d'échec, ils sont remis en place.
        public ResultatInstallation Installer(ResultatVerification v)
        {
            var res = new ResultatInstallation();
            string temp = Path.Combine(dossier, DossierTemporaire);
            string sauvegarde = Path.Combine(dossier, DossierSauvegarde);
            var aRemplacer = new List<FichierDistant>();
            string exeTemp = null;
            try
            {
                SupprimerDossier(temp);
                DirectoryInfo infoTemp = Directory.CreateDirectory(temp);
                try { infoTemp.Attributes |= FileAttributes.Hidden; } catch (Exception) { }

                if (v.AppliMaj)
                {
                    foreach (FichierDistant f in v.Distant.Fichiers)
                    {
                        string local = Path.Combine(dossier, f.Nom);
                        if (File.Exists(local) && string.Equals(Sha256Fichier(local), f.Sha256, StringComparison.OrdinalIgnoreCase)) continue;
                        byte[] d = Telecharger(Adresse(f.Nom), DelaiFichierMs, TailleMax);
                        Controler(d, f.Taille, f.Sha256, f.Nom);
                        File.WriteAllBytes(Path.Combine(temp, f.Nom), d);
                        aRemplacer.Add(f);
                    }
                }
                if (v.LanceurMaj)
                {
                    try
                    {
                        LanceurDistant l = v.Distant.Lanceur;
                        byte[] d = Telecharger(Adresse(l.Nom), DelaiFichierMs, TailleMax);
                        Controler(d, l.Taille, l.Sha256, l.Nom);
                        exeTemp = Path.Combine(temp, "lanceur.nouveau");
                        File.WriteAllBytes(exeTemp, d);
                    }
                    catch (Exception ex)
                    {
                        exeTemp = null;
                        res.ErreurLanceur = ex.Message;
                        Journal("Lanceur : téléchargement impossible : " + ex.Message);
                    }
                }
            }
            catch (Exception ex)
            {
                SupprimerDossierSilencieux(temp);
                res.Etat = EtatInstallation.EchecRienModifie;
                res.Erreur = ex.Message;
                return res;
            }

            // Sauvegarde de la version actuelle (une seule génération conservée)
            var existants = new List<string>();
            try
            {
                // La sauvegarde précédente n'est remplacée que si des fichiers de l'application changent :
                // une mise à jour du lanceur seul y ajoute l'ancien lanceur sans effacer l'ancien script
                if (aRemplacer.Count > 0)
                {
                    SupprimerDossier(sauvegarde);
                    Directory.CreateDirectory(sauvegarde);
                }
                else if (exeTemp != null) Directory.CreateDirectory(sauvegarde);
                if (aRemplacer.Count > 0 || exeTemp != null)
                {
                    foreach (FichierDistant f in aRemplacer)
                    {
                        string local = Path.Combine(dossier, f.Nom);
                        if (File.Exists(local)) { File.Copy(local, Path.Combine(sauvegarde, f.Nom), true); existants.Add(f.Nom); }
                    }
                    string manifesteLocal = Path.Combine(dossier, NomManifeste);
                    if (File.Exists(manifesteLocal)) File.Copy(manifesteLocal, Path.Combine(sauvegarde, NomManifeste), true);
                    if (exeTemp != null && File.Exists(cheminLanceur)) File.Copy(cheminLanceur, Path.Combine(sauvegarde, Path.GetFileName(cheminLanceur)), true);
                }
            }
            catch (Exception ex)
            {
                SupprimerDossierSilencieux(temp);
                res.Etat = EtatInstallation.EchecRienModifie;
                res.Erreur = "sauvegarde de la version actuelle impossible : " + ex.Message;
                return res;
            }

            // Remplacement des fichiers de l'application
            var remplaces = new List<string>();
            try
            {
                foreach (FichierDistant f in aRemplacer)
                {
                    File.Copy(Path.Combine(temp, f.Nom), Path.Combine(dossier, f.Nom), true);
                    remplaces.Add(f.Nom);
                }
                if (v.AppliMaj) File.WriteAllBytes(Path.Combine(dossier, NomManifeste), v.ManifesteBrut);
                res.FichiersRemplaces = remplaces.Count;
            }
            catch (Exception ex)
            {
                bool restaure = true;
                foreach (string nom in remplaces)
                {
                    try
                    {
                        string local = Path.Combine(dossier, nom);
                        if (existants.Contains(nom)) File.Copy(Path.Combine(sauvegarde, nom), local, true);
                        else File.Delete(local);
                    }
                    catch (Exception) { restaure = false; }
                }
                SupprimerDossierSilencieux(temp);
                res.Etat = restaure ? EtatInstallation.EchecRienModifie : EtatInstallation.EchecRestaurationIncomplete;
                res.Erreur = ex.Message;
                return res;
            }

            // Remplacement du lanceur : un exécutable en cours d'exécution peut être renommé, pas écrasé
            if (exeTemp != null)
            {
                string ancien = cheminLanceur + ".ancien";
                try
                {
                    if (File.Exists(ancien)) File.Delete(ancien);
                    File.Move(cheminLanceur, ancien);
                    try { File.Move(exeTemp, cheminLanceur); }
                    catch (Exception) { File.Move(ancien, cheminLanceur); throw; }
                    res.LanceurRemplace = true;
                }
                catch (Exception ex)
                {
                    res.ErreurLanceur = ex.Message;
                    Journal("Lanceur : remplacement impossible : " + ex.Message);
                }
            }
            SupprimerDossierSilencieux(temp);
            res.Etat = EtatInstallation.Reussie;
            return res;
        }

        static void Controler(byte[] d, long taille, string sha, string nom)
        {
            if (d.LongLength != taille) throw new InvalidDataException(string.Format("taille inattendue pour {0} ({1} octets au lieu de {2})", nom, d.LongLength, taille));
            if (!string.Equals(Sha256(d), sha, StringComparison.OrdinalIgnoreCase)) throw new InvalidDataException("empreinte SHA-256 incorrecte pour " + nom + " (publication en cours ? réessayez dans quelques minutes)");
        }

        // Restes d'une mise à jour précédente : ancien lanceur renommé, dossier temporaire
        public void NettoyerRestes()
        {
            string ancien = cheminLanceur + ".ancien";
            for (int essai = 0; essai < 10 && File.Exists(ancien); essai++)
            {
                try { File.Delete(ancien); }
                catch (Exception) { System.Threading.Thread.Sleep(300); }
            }
            SupprimerDossierSilencieux(Path.Combine(dossier, DossierTemporaire));
        }

        static void SupprimerDossier(string chemin)
        {
            if (Directory.Exists(chemin)) Directory.Delete(chemin, true);
        }

        static void SupprimerDossierSilencieux(string chemin)
        {
            try { SupprimerDossier(chemin); } catch (Exception) { }
        }
    }
}
