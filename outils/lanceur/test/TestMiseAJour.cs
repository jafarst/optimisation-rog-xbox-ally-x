// Tests de la logique de mise à jour (exécutables sous Mono) : sh outils/lanceur/test/tester.sh
// Le « dépôt distant » est un dossier local lu en file:// ; aucun accès réseau.
using System;
using System.IO;
using System.Text;
using OptimiseurXboxAllyX;

static class Tests
{
    static int echecs;
    static string racine;

    static void Verifier(bool condition, string libelle)
    {
        Console.WriteLine((condition ? "  OK    " : "  ECHEC ") + libelle);
        if (!condition) echecs++;
    }

    static string Dossier(string nom)
    {
        string d = Path.Combine(racine, nom);
        if (Directory.Exists(d)) Directory.Delete(d, true);
        Directory.CreateDirectory(d);
        return d;
    }

    static void CopierDistant(string distantSource, string cible)
    {
        foreach (string f in Directory.GetFiles(distantSource)) File.Copy(f, Path.Combine(cible, Path.GetFileName(f)), true);
    }

    static MiseAJour Creer(string distant, string local, string version)
    {
        string exe = Path.Combine(local, "OptimiseurXboxAllyX.exe");
        if (!File.Exists(exe)) File.WriteAllText(exe, "ancien lanceur");
        var m = new MiseAJour(new Uri(distant + Path.DirectorySeparatorChar).AbsoluteUri, local, exe, MiseAJour.LireVersion(version));
        m.Journal = delegate (string s) { Console.WriteLine("        journal : " + s); };
        return m;
    }

    static string Remplacer(string json, string ancien, string nouveau)
    {
        if (json.IndexOf(ancien, StringComparison.Ordinal) < 0) throw new Exception("motif absent : " + ancien);
        return json.Replace(ancien, nouveau);
    }

    static int Main(string[] args)
    {
        string publie = Path.GetFullPath(args[0]);   // dossier OptimiseurPC du dépôt
        racine = Path.GetFullPath(args[1]);
        Directory.CreateDirectory(racine);
        string jsonPublie = File.ReadAllText(Path.Combine(publie, "version.json"), Encoding.UTF8);
        Manifeste mp = MiseAJour.LireManifeste(File.ReadAllBytes(Path.Combine(publie, "version.json")));
        string vPub = mp.Version;

        Console.WriteLine("1. Versions");
        Verifier(MiseAJour.LireVersion("1.3") == MiseAJour.LireVersion("1.3.0"), "1.3 = 1.3.0");
        Verifier(MiseAJour.LireVersion("1.10") > MiseAJour.LireVersion("1.9"), "1.10 > 1.9");
        Verifier(MiseAJour.LireVersion("abc") == null, "version illisible -> null");
        Verifier(MiseAJour.Affiche(MiseAJour.LireVersion("1.4")) == "1.4" && MiseAJour.Affiche(MiseAJour.LireVersion("1.4.1")) == "1.4.1", "affichage 1.4 / 1.4.1");

        Console.WriteLine("2. Version publiée, lanceur à jour : rien à faire");
        string distant = Dossier("distant_a");
        CopierDistant(publie, distant);
        string local = Dossier("local_a");
        CopierDistant(publie, local);
        var maj = Creer(distant, local, mp.Lanceur.Version);
        ResultatVerification r = maj.Verifier();
        Verifier(r.Reussi, "vérification réussie (" + r.Erreur + ")");
        Verifier(!r.AppliMaj && !r.LanceurMaj, "aucune mise à jour proposée");

        Console.WriteLine("3. Version locale plus ancienne : mise à jour et sauvegarde");
        string ps1Local = Path.Combine(local, MiseAJour.NomScript);
        string ancienScript = File.ReadAllText(ps1Local, Encoding.UTF8).Replace("$script:AppVersion = '" + vPub + "'", "$script:AppVersion = '1.2'");
        File.WriteAllText(ps1Local, ancienScript, new UTF8Encoding(true));
        File.Delete(Path.Combine(local, "Lancer_OptimiseurPC.bat"));
        r = maj.Verifier();
        Verifier(r.Reussi && r.AppliMaj && MiseAJour.Affiche(r.VersionLocale) == "1.2", "mise à jour proposée depuis 1.2");
        ResultatInstallation res = maj.Installer(r);
        Verifier(res.Etat == EtatInstallation.Reussie, "installation réussie (" + res.Erreur + ")");
        Verifier(res.FichiersRemplaces == 2, "2 fichiers remplacés (script et .bat), LISEZMOI identique ignoré : " + res.FichiersRemplaces);
        Verifier(MiseAJour.Sha256Fichier(ps1Local) == MiseAJour.Sha256Fichier(Path.Combine(publie, MiseAJour.NomScript)), "script identique à la version publiée");
        Verifier(File.ReadAllText(Path.Combine(local, MiseAJour.DossierSauvegarde, MiseAJour.NomScript), Encoding.UTF8).Contains("'1.2'"), "ancien script conservé dans ancienne_version");
        Verifier(!File.Exists(Path.Combine(local, MiseAJour.DossierSauvegarde, "Lancer_OptimiseurPC.bat")), "fichier absent avant : rien à sauvegarder");
        Verifier(!Directory.Exists(Path.Combine(local, MiseAJour.DossierTemporaire)), "dossier temporaire supprimé");
        Verifier(!maj.Verifier().AppliMaj, "plus rien à faire ensuite");

        Console.WriteLine("4. Empreinte incorrecte côté distant : rien n'est modifié");
        string distantB = Dossier("distant_b");
        CopierDistant(publie, distantB);
        string ps1Distant = Path.Combine(distantB, MiseAJour.NomScript);
        byte[] octets = File.ReadAllBytes(ps1Distant);
        octets[octets.Length - 3] ^= 0x01;
        File.WriteAllBytes(ps1Distant, octets);
        string localB = Dossier("local_b");
        CopierDistant(publie, localB);
        File.WriteAllText(Path.Combine(localB, MiseAJour.NomScript), ancienScript, new UTF8Encoding(true));
        string avant = MiseAJour.Sha256Fichier(Path.Combine(localB, MiseAJour.NomScript));
        var majB = Creer(distantB, localB, mp.Lanceur.Version);
        r = majB.Verifier();
        res = majB.Installer(r);
        Verifier(res.Etat == EtatInstallation.EchecRienModifie, "échec signalé : " + res.Erreur);
        Verifier(avant == MiseAJour.Sha256Fichier(Path.Combine(localB, MiseAJour.NomScript)), "script local inchangé");
        Verifier(!Directory.Exists(Path.Combine(localB, MiseAJour.DossierSauvegarde)), "aucune sauvegarde créée");

        Console.WriteLine("5. Dossier vide : installation complète");
        string localC = Dossier("local_c");
        var majC = Creer(distant, localC, mp.Lanceur.Version);
        r = majC.Verifier();
        Verifier(r.Reussi && r.AppliMaj && r.VersionLocale == null, "fichiers absents détectés");
        res = majC.Installer(r);
        Verifier(res.Etat == EtatInstallation.Reussie && File.Exists(Path.Combine(localC, MiseAJour.NomScript)) && File.Exists(Path.Combine(localC, "version.json")), "script et manifeste installés");

        Console.WriteLine("6. Nouveau lanceur publié : remplacement par renommage");
        string distantD = Dossier("distant_d");
        CopierDistant(publie, distantD);
        string faux = "nouveau lanceur";
        File.WriteAllText(Path.Combine(distantD, "OptimiseurXboxAllyX.exe"), faux);
        string json = Remplacer(jsonPublie, "\"version\": \"" + mp.Lanceur.Version + "\"", "\"version\": \"9.0\"");
        json = Remplacer(json, mp.Lanceur.Sha256, MiseAJour.Sha256(Encoding.UTF8.GetBytes(faux)));
        json = Remplacer(json, "\"taille\": " + mp.Lanceur.Taille, "\"taille\": " + faux.Length);
        File.WriteAllText(Path.Combine(distantD, "version.json"), json, new UTF8Encoding(false));
        string localD = Dossier("local_d");
        CopierDistant(publie, localD);
        File.WriteAllText(Path.Combine(localD, "OptimiseurXboxAllyX.exe"), "ancien lanceur");
        Directory.CreateDirectory(Path.Combine(localD, MiseAJour.DossierSauvegarde));
        File.WriteAllText(Path.Combine(localD, MiseAJour.DossierSauvegarde, MiseAJour.NomScript), "script de la version précédente");
        var majD = Creer(distantD, localD, mp.Lanceur.Version);
        r = majD.Verifier();
        Verifier(r.Reussi && r.LanceurMaj && !r.AppliMaj, "lanceur 9.0 proposé seul");
        res = majD.Installer(r);
        Verifier(res.Etat == EtatInstallation.Reussie && res.LanceurRemplace, "lanceur remplacé (" + res.ErreurLanceur + ")");
        Verifier(File.ReadAllText(Path.Combine(localD, "OptimiseurXboxAllyX.exe")) == faux, "nouveau lanceur en place");
        Verifier(File.ReadAllText(Path.Combine(localD, MiseAJour.DossierSauvegarde, "OptimiseurXboxAllyX.exe")) == "ancien lanceur", "ancien lanceur sauvegardé");
        Verifier(File.Exists(Path.Combine(localD, MiseAJour.DossierSauvegarde, MiseAJour.NomScript)), "mise à jour du lanceur seul : sauvegarde du script précédent conservée");
        majD.NettoyerRestes();
        Verifier(!File.Exists(Path.Combine(localD, "OptimiseurXboxAllyX.exe.ancien")), "fichier .ancien supprimé au lancement suivant");

        Console.WriteLine("7. Manifestes refusés");
        string[,] cas = {
            { "\"nom\": \"LISEZMOI.txt\"", "\"nom\": \"../LISEZMOI.txt\"", "chemin relatif" },
            { "\"nom\": \"LISEZMOI.txt\"", "\"nom\": \"LISEZMOI.dll\"", "extension non autorisée" },
            { "\"nom\": \"OptimiseurPC.ps1\"", "\"nom\": \"Autre.ps1\"", "script principal absent" },
            { "\"version\": \"" + vPub + "\"", "\"version\": \"x\"", "version illisible" },
            { "\"nom\": \"OptimiseurXboxAllyX.exe\"", "\"nom\": \"OptimiseurXboxAllyX.bat\"", "lanceur non .exe" },
        };
        for (int i = 0; i < cas.GetLength(0); i++)
        {
            string d = Dossier("distant_refus_" + i);
            CopierDistant(publie, d);
            File.WriteAllText(Path.Combine(d, "version.json"), Remplacer(jsonPublie, cas[i, 0], cas[i, 1]), new UTF8Encoding(false));
            ResultatVerification rr = Creer(d, Dossier("local_refus_" + i), mp.Lanceur.Version).Verifier();
            Verifier(!rr.Reussi, cas[i, 2] + " : " + rr.Erreur);
        }

        Console.WriteLine("8. Ligne de version au-delà de 2000 lignes");
        string localE = Dossier("local_e");
        var sbLong = new StringBuilder();
        for (int k = 0; k < 5000; k++) sbLong.AppendLine("# ligne de remplissage " + k);
        sbLong.AppendLine("$script:AppVersion = '7.2'");
        File.WriteAllText(Path.Combine(localE, MiseAJour.NomScript), sbLong.ToString(), new UTF8Encoding(true));
        Verifier(MiseAJour.Affiche(Creer(distant, localE, "1.0").VersionLocale()) == "7.2", "version lue à la ligne 5001");

        Console.WriteLine("9. Dépôt injoignable");
        ResultatVerification rx = Creer(Path.Combine(racine, "inexistant"), Dossier("local_x"), "1.0").Verifier();
        Verifier(!rx.Reussi, "échec silencieux : " + rx.Erreur);

        Console.WriteLine(echecs == 0 ? "RÉSULTAT : OK" : "RÉSULTAT : " + echecs + " ÉCHEC(S)");
        return echecs == 0 ? 0 : 1;
    }
}
