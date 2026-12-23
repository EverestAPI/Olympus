using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Text.RegularExpressions;

namespace Olympus {
    public partial class CmdInstallMod : Cmd<string, string, string, string, IEnumerator> {

        public override IEnumerator Run(string root, string url, string mirrorName, string mirrorPreferences) {
            string mods = Path.Combine(root, "Mods");
            if (!Directory.Exists(mods)) {
                Directory.CreateDirectory(mods);
            }

            string from = null;
            bool fromIsTmp = false;

            try {
                List<object> yamlRoot = null;

                if (url.StartsWith("file://")) {
                    fromIsTmp = false;
                    from = url.Substring("file://".Length).Replace('/', Path.DirectorySeparatorChar);
                    if (from.StartsWith(mods + "/")) {
                        throw new Exception($"{Path.GetFileName(from)} is already in the mods folder");
                    }

                } else {
                    fromIsTmp = true;
                    from = Path.Combine(mods, $"tmpdownload-{DateTime.Now:yyyyMMdd-HHmmss}.zip.part");
                    if (File.Exists(from)) {
                        File.Delete(from);
                    }

                    Exception[] ea = new Exception[1];

                    foreach (string mirroredUrl in CmdUpdateAllMods.GetAllMirrorUrls(url, mirrorName, mirrorPreferences)) {
                        yield return Status(string.Format(Lang.Get("downloading_mod_from"), mirroredUrl), false, "download", false);
                        ea = new Exception[1];
                        using (FileStream zipStream = File.Open(from, FileMode.Create, FileAccess.ReadWrite, FileShare.ReadWrite | FileShare.Delete)) {
                            yield return Try(Download(mirroredUrl, 0, zipStream), ea);
                        }

                        if (ea[0] != null) {
                            yield return Status(string.Format(Lang.Get("mod_download_failed"), mirroredUrl) + "\n" + ea[0], false, "download", false);
                            continue; // to the next mirror
                        } else {
                            break; // out of the loop
                        }
                    }

                    if (ea[0] != null) {
                        throw ea[0]; // we went through all mirrors and still have an error!
                    }
                }

                using (FileStream zipStream = File.Open(from, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
                    yield return Status(Lang.Get("parsing_everest_yaml"), false, "download", false);
                    using (ZipArchive zip = new ZipArchive(zipStream, ZipArchiveMode.Read)) {
                        ZipArchiveEntry entry = zip.GetEntry("everest.yaml") ?? zip.GetEntry("everest.yml");
                        if (entry == null) {
                            throw new Exception("everest.yaml not found - is this a Celeste mod?");
                        }
                        using (Stream stream = entry.Open())
                        using (StreamReader reader = new StreamReader(stream)) {
                            yamlRoot = YamlHelper.Deserializer.Deserialize(reader) as List<object>;
                        }
                    }
                }

                if ((yamlRoot == null) || (yamlRoot.Count == 0) ||
                    !(yamlRoot[0] is Dictionary<object, object> yamlEntry) ||
                    !yamlEntry.TryGetValue("Name", out object yamlName) ||
                    !(yamlName is string name)) {
                    throw new Exception("everest.yaml malformed - is this a Celeste mod?");
                }

                if (forbiddenCharacters().IsMatch(name)) {
                    throw new Exception($"The everest.yaml name \"{name}\" contains forbidden characters");
                }

                if (fromIsTmp) {
                    yield return Status(string.Format(Lang.Get("moving_mod"), name), false, "download", false);
                } else {
                    yield return Status(string.Format(Lang.Get("copying_mod"), name), false, "download", false);
                }

                string path = Path.Combine(mods, $"{name}.zip");
                if (File.Exists(path)) {
                    File.Delete(path);
                }

                if (fromIsTmp) {
                    File.Move(from, path);
                } else {
                    File.Copy(from, path);
                }

                yield return Status(string.Format(Lang.Get("mod_successfully_installed"), name), 1f, "done", false);
                yield return StatusSilent("#modid" + name, 1f, "done", false);
            } finally {
                if (fromIsTmp && !string.IsNullOrEmpty(from) && File.Exists(from)) {
                    File.Delete(from);
                }
            }
        }

        [GeneratedRegex("[/\\*?:\"<>|\r\n]")]
        private static partial Regex forbiddenCharacters();
    }
}
