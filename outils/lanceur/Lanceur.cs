// Optimiseur Xbox Ally X - lanceur : recherche de mise à jour sur GitHub à chaque lancement,
// installation après accord de l'utilisateur, puis ouverture de l'Optimiseur PC en administrateur.
// Le lanceur lui-même tourne avec les droits normaux (manifeste asInvoker) ; seul PowerShell est élevé.
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.Versioning;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("Optimiseur Xbox Ally X")]
[assembly: AssemblyDescription("Lanceur et mises à jour de l'Optimiseur PC")]
[assembly: AssemblyProduct("Optimisation ROG Xbox Ally X")]
[assembly: AssemblyVersion(OptimiseurXboxAllyX.Programme.VersionTexte + ".0.0")]
[assembly: AssemblyFileVersion(OptimiseurXboxAllyX.Programme.VersionTexte + ".0.0")]
// Cible déclarée : .NET Framework 4.8 (protocoles TLS choisis par Windows, TLS 1.2 et 1.3)
[assembly: TargetFramework(".NETFramework,Version=v4.8", FrameworkDisplayName = ".NET Framework 4.8")]

namespace OptimiseurXboxAllyX
{
    static class Programme
    {
        public const string VersionTexte = "1.0";
        public const string Titre = "Optimiseur Xbox Ally X";
        const string AdresseBase = "https://raw.githubusercontent.com/jafarst/optimisation-rog-xbox-ally-x/main/OptimiseurPC/";
        const string AdresseDepot = "https://github.com/jafarst/optimisation-rog-xbox-ally-x";
        static readonly object verrouJournal = new object();
        static string fichierJournal;

        [STAThread]
        static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string exe = Path.GetFullPath(Assembly.GetExecutingAssembly().Location);
            string dossier = Path.GetDirectoryName(exe);
            bool sansMaj = false, apresMaj = false;
            foreach (string a in args)
            {
                if (string.Equals(a, "--sans-maj", StringComparison.OrdinalIgnoreCase)) sansMaj = true;
                if (string.Equals(a, "--apres-maj", StringComparison.OrdinalIgnoreCase)) apresMaj = true;
            }
            PreparerJournal();
            Journal("Lanceur " + VersionTexte + " démarré dans " + dossier + (apresMaj ? " (après mise à jour du lanceur)" : ""));
            ActiverTls();

            var maj = new MiseAJour(AdresseBase, dossier, exe, MiseAJour.LireVersion(VersionTexte));
            maj.Journal = Journal;
            maj.NettoyerRestes();

            if (EstLecteurReseau(dossier))
            {
                Message("Le dossier de l'Optimiseur est sur un lecteur réseau, en général invisible pour la session administrateur.\n\nCopiez le dossier OptimiseurPC sur le disque de la console (par exemple dans Documents), puis relancez.", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 1;
            }

            if (!sansMaj && !apresMaj)
            {
                bool proprietaire;
                using (var mutex = new Mutex(true, @"Local\OptimiseurXboxAllyX_Lanceur", out proprietaire))
                {
                    if (proprietaire)
                    {
                        try { if (ProposerMiseAJour(maj, exe, dossier)) return 0; }
                        finally { mutex.ReleaseMutex(); }
                    }
                    else
                    {
                        // Second appui pendant la recherche : le premier lanceur ouvrira l'Optimiseur (une seule instance)
                        Journal("Un autre lanceur est déjà en cours : fermeture sans ouvrir une seconde instance.");
                        return 0;
                    }
                }
            }
            return LancerOptimiseur(dossier);
        }

        // ---------- Mise à jour ----------
        // Renvoie true si un nouveau lanceur a été démarré (le lanceur actuel doit alors se fermer)
        static bool ProposerMiseAJour(MiseAJour maj, string exe, string dossier)
        {
            ResultatVerification r = null;
            bool termine = ExecuterAvecAttente("Recherche de mise à jour...", delegate { r = maj.Verifier(); }, 20000);
            if (!termine || r == null) { Journal("Recherche de mise à jour : délai dépassé."); return false; }
            if (!r.Reussi) { Journal("Recherche de mise à jour impossible : " + r.Erreur); return false; }
            if (!r.AppliMaj && !r.LanceurMaj) { Journal("Optimiseur à jour."); return false; }

            DialogResult choix = Message(TexteProposition(r), MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (choix != DialogResult.Yes) { Journal("Mise à jour reportée par l'utilisateur."); return false; }

            ResultatInstallation res = null;
            Exception erreur = null;
            string texteAttente = r.AppliMaj ? "Téléchargement de la version " + MiseAJour.Affiche(r.VersionDistante) + "..." : "Mise à jour du lanceur...";
            ExecuterAvecAttente(texteAttente, delegate
            {
                try { res = maj.Installer(r); } catch (Exception ex) { erreur = ex; }
            }, 0);
            if (erreur != null || res == null)
            {
                string m = erreur != null ? erreur.Message : "erreur inconnue";
                Journal("Mise à jour : échec inattendu : " + m);
                Message("La mise à jour n'a pas abouti : " + m + "\n\nLa version actuelle va s'ouvrir.", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return false;
            }
            if (res.Etat == EtatInstallation.EchecRienModifie)
            {
                Journal("Mise à jour : échec, aucun fichier modifié : " + res.Erreur);
                string texte = "La mise à jour n'a pas abouti : " + res.Erreur + "\n\nAucun fichier n'a été modifié ; la version actuelle va s'ouvrir.";
                if (res.Erreur != null && res.Erreur.IndexOf("accès", StringComparison.OrdinalIgnoreCase) >= 0)
                    texte += "\n\nSi le dossier est dans « Program Files », déplacez le dossier OptimiseurPC dans Documents.";
                Message(texte, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return false;
            }
            if (res.Etat == EtatInstallation.EchecRestaurationIncomplete)
            {
                Journal("Mise à jour : échec et restauration incomplète : " + res.Erreur);
                Message("La mise à jour a échoué et l'ancienne version n'a pas pu être entièrement remise en place : " + res.Erreur +
                    "\n\nCopiez le contenu du dossier « " + MiseAJour.DossierSauvegarde + " » dans le dossier de l'Optimiseur, ou téléchargez à nouveau l'Optimiseur depuis :\n" + AdresseDepot, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return false;
            }

            Journal(string.Format("Mise à jour installée : {0} fichier(s) remplacé(s), lanceur remplacé : {1}.", res.FichiersRemplaces, res.LanceurRemplace));
            if (res.ErreurLanceur != null)
            {
                Message("L'Optimiseur est à jour, mais le lanceur n'a pas pu être remplacé (" + res.ErreurLanceur + ").\n\nIl sera proposé de nouveau au prochain lancement.", MessageBoxButtons.OK, MessageBoxIcon.Information);
            }
            if (res.LanceurRemplace)
            {
                try
                {
                    var psi = new ProcessStartInfo(exe, "--apres-maj");
                    psi.UseShellExecute = true;
                    psi.WorkingDirectory = dossier;
                    Process.Start(psi);
                    return true;
                }
                catch (Exception ex)
                {
                    Journal("Démarrage du nouveau lanceur impossible : " + ex.Message);
                }
            }
            return false;
        }

        static string TexteProposition(ResultatVerification r)
        {
            var sb = new StringBuilder();
            string date = DateLisible(r.Distant.Date);
            if (r.AppliMaj)
            {
                if (r.VersionLocale == null)
                {
                    sb.Append("Les fichiers de l'Optimiseur PC sont absents de ce dossier.\n\n");
                    sb.Append("Télécharger la version " + MiseAJour.Affiche(r.VersionDistante) + date + " depuis GitHub ?");
                }
                else
                {
                    sb.Append("Une nouvelle version de l'Optimiseur PC est disponible.\n\n");
                    sb.Append("Version installée : " + MiseAJour.Affiche(r.VersionLocale) + "\n");
                    sb.Append("Nouvelle version : " + MiseAJour.Affiche(r.VersionDistante) + date + "\n");
                }
            }
            if (r.LanceurMaj)
            {
                sb.Append(r.AppliMaj ? "\n" : "Une nouvelle version du lanceur est disponible.\n\n");
                sb.Append("Lanceur : " + Programme.VersionTexte + " -> " + MiseAJour.Affiche(r.VersionLanceurDistante) + "\n");
            }
            if (r.Distant.Nouveautes != null && r.Distant.Nouveautes.Length > 0)
            {
                sb.Append("\nNouveautés :\n");
                int n = 0;
                foreach (string ligne in r.Distant.Nouveautes)
                {
                    if (string.IsNullOrEmpty(ligne)) continue;
                    if (++n > 12) { sb.Append("- ...\n"); break; }
                    string l = ligne.Trim();
                    if (l.Length > 160) l = l.Substring(0, 157) + "...";
                    sb.Append("- " + l + "\n");
                }
            }
            if (r.VersionLocale != null || !r.AppliMaj)
            {
                sb.Append("\nInstaller maintenant ?\n\n");
                sb.Append("Oui : installation puis ouverture de l'Optimiseur.\nNon : ouverture de la version actuelle (la mise à jour sera proposée au prochain lancement).\n");
                sb.Append("La version remplacée est conservée dans le dossier « " + MiseAJour.DossierSauvegarde + " ».");
            }
            return sb.ToString();
        }

        static string DateLisible(string iso)
        {
            DateTime d;
            if (!string.IsNullOrEmpty(iso) && DateTime.TryParseExact(iso, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out d))
                return " du " + d.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
            return "";
        }

        // Exécute un travail sur un autre fil pendant qu'une petite fenêtre d'attente est affichée.
        // delaiMaxMs > 0 : la fenêtre se ferme au bout de ce délai même si le travail n'est pas fini (renvoie false).
        static bool ExecuterAvecAttente(string texte, ThreadStart travail, int delaiMaxMs)
        {
            bool fini = false;
            using (var fenetre = new FenetreAttente(texte))
            {
                var fil = new Thread(delegate ()
                {
                    try { travail(); }
                    catch (Exception ex) { Journal("Erreur : " + ex.Message); }
                    finally
                    {
                        fini = true;
                        try { fenetre.BeginInvoke(new MethodInvoker(fenetre.Terminer)); } catch (Exception) { }
                    }
                });
                fil.IsBackground = true;
                System.Windows.Forms.Timer minuterie = null;
                if (delaiMaxMs > 0)
                {
                    minuterie = new System.Windows.Forms.Timer();
                    minuterie.Interval = delaiMaxMs;
                    minuterie.Tick += delegate { minuterie.Stop(); fenetre.Terminer(); };
                }
                fenetre.Shown += delegate { fil.Start(); if (minuterie != null) minuterie.Start(); };
                Application.Run(fenetre);
                if (minuterie != null) { minuterie.Stop(); minuterie.Dispose(); }
            }
            return fini;
        }

        // Boîte de message au premier plan : propriétaire invisible « TopMost » (le lanceur n'a plus de fenêtre à ce stade)
        public static DialogResult Message(string texte, MessageBoxButtons boutons, MessageBoxIcon icone)
        {
            using (var proprietaire = new Form())
            {
                proprietaire.TopMost = true;
                proprietaire.ShowInTaskbar = false;
                proprietaire.FormBorderStyle = FormBorderStyle.None;
                proprietaire.StartPosition = FormStartPosition.CenterScreen;
                proprietaire.Size = new Size(1, 1);
                proprietaire.Opacity = 0;
                proprietaire.Show();
                proprietaire.Activate();
                return MessageBox.Show(proprietaire, texte, Titre, boutons, icone, MessageBoxDefaultButton.Button1);
            }
        }

        // ---------- Ouverture de l'Optimiseur ----------
        static int LancerOptimiseur(string dossier)
        {
            string script = Path.Combine(dossier, MiseAJour.NomScript);
            if (!File.Exists(script))
            {
                Message("Le fichier " + MiseAJour.NomScript + " est introuvable dans le dossier :\n" + dossier +
                    "\n\nGardez OptimiseurXboxAllyX.exe dans le dossier OptimiseurPC, à côté de " + MiseAJour.NomScript +
                    ", ou relancez-le avec une connexion Internet pour télécharger les fichiers.\n\nProjet : " + AdresseDepot, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            // Windows PowerShell 5.1 64 bits (Sysnative si le lanceur tournait en 32 bits sur un Windows 64 bits)
            string sousDossier = (Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess) ? "Sysnative" : "System32";
            string powershell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), sousDossier, @"WindowsPowerShell\v1.0\powershell.exe");
            var psi = new ProcessStartInfo(powershell, "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + script + "\"");
            psi.UseShellExecute = true;
            psi.Verb = "runas";
            psi.WorkingDirectory = dossier;
            psi.WindowStyle = ProcessWindowStyle.Hidden;
            try
            {
                Process.Start(psi);
                Journal("Optimiseur ouvert.");
                return 0;
            }
            catch (Win32Exception ex)
            {
                if (ex.NativeErrorCode == 1223) { Journal("Autorisation administrateur refusée."); return 2; }
                Journal("Ouverture impossible : " + ex.Message);
                Message("L'Optimiseur PC n'a pas pu être ouvert : " + ex.Message, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }

        static bool EstLecteurReseau(string dossier)
        {
            try
            {
                if (dossier.StartsWith(@"\\")) return false; // chemin UNC : visible de la session administrateur
                string racine = Path.GetPathRoot(dossier);
                return !string.IsNullOrEmpty(racine) && racine.Length <= 3 && new DriveInfo(racine).DriveType == DriveType.Network;
            }
            catch (Exception) { return false; }
        }

        // Sans cible 4.7 ou plus reconnue, .NET pourrait se limiter à TLS 1.0 : TLS 1.2 est alors ajouté
        static void ActiverTls()
        {
            try
            {
                SecurityProtocolType p = ServicePointManager.SecurityProtocol;
                if ((int)p != 0 && ((int)p & 3072) == 0) ServicePointManager.SecurityProtocol = p | (SecurityProtocolType)3072;
            }
            catch (Exception) { }
        }

        // ---------- Journal (%LOCALAPPDATA%\OptimiseurPC\lanceur.log) ----------
        static void PreparerJournal()
        {
            try
            {
                string d = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OptimiseurPC");
                Directory.CreateDirectory(d);
                fichierJournal = Path.Combine(d, "lanceur.log");
                var info = new FileInfo(fichierJournal);
                if (info.Exists && info.Length > 256 * 1024)
                {
                    string ancien = fichierJournal + ".1";
                    if (File.Exists(ancien)) File.Delete(ancien);
                    File.Move(fichierJournal, ancien);
                }
            }
            catch (Exception) { fichierJournal = null; }
        }

        public static void Journal(string message)
        {
            if (fichierJournal == null) return;
            try
            {
                lock (verrouJournal)
                    File.AppendAllText(fichierJournal, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss", CultureInfo.InvariantCulture) + "  " + message + Environment.NewLine, new UTF8Encoding(false));
            }
            catch (Exception) { }
        }
    }

    // Petite fenêtre d'attente (non fermable par l'utilisateur pendant le travail)
    class FenetreAttente : Form
    {
        bool termine;

        public FenetreAttente(string texte)
        {
            SuspendLayout();
            AutoScaleDimensions = new SizeF(96F, 96F);
            AutoScaleMode = AutoScaleMode.Dpi;
            Text = Programme.Titre;
            Font = SystemFonts.MessageBoxFont;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            ControlBox = false;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ShowInTaskbar = true;
            TopMost = true;
            ClientSize = new Size(400, 92);
            var etiquette = new Label();
            etiquette.Text = texte;
            etiquette.AutoSize = false;
            etiquette.Location = new Point(18, 16);
            etiquette.Size = new Size(364, 26);
            var barre = new ProgressBar();
            barre.Style = ProgressBarStyle.Marquee;
            barre.MarqueeAnimationSpeed = 30;
            barre.Location = new Point(18, 50);
            barre.Size = new Size(364, 20);
            Controls.Add(etiquette);
            Controls.Add(barre);
            try { Icon = Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); } catch (Exception) { }
            ResumeLayout(false);
        }

        public void Terminer()
        {
            if (termine) return;
            termine = true;
            Close();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!termine && e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
            base.OnFormClosing(e);
        }
    }
}
