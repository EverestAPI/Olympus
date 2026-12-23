using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;

namespace Olympus {
    public class CmdInstallOlympus : Cmd<string, IEnumerator> {
        private static readonly Logger log = new Logger(nameof(CmdInstallOlympus));

        public override IEnumerator Run(string id) {
            yield return Status("Updating Olympus", false, "", false);

            JObject artifacts;
            using (MemoryStream stream = new MemoryStream()) {
                yield return Download($"https://dev.azure.com/EverestAPI/Olympus/_apis/build/builds/{id}/artifacts", 0, stream);
                stream.Seek(0, SeekOrigin.Begin);
                using (StreamReader reader = new StreamReader(stream))
                using (JsonTextReader json = new JsonTextReader(reader)) {
                    artifacts = (JObject) JToken.ReadFrom(json);
                }
            }

#if WIN32
            List<string> wanted = new List<string> {
                "update",
                "windows.update"
            };
#else
#if !MACOS
            List<string> wanted = new List<string> {
                "update",
                "linux.update"
            };
#else
            List<string> wanted = new List<string> {
                "update",
                "macos.update"
            };
#endif
#endif

            yield return Status("Filtering artifacts", false, "download", false);
            string[] names = artifacts.Value<JArray>("value").Cast<JObject>()
                .Select(a => a.Value<string>("name"))
                .Where(name => wanted.Contains(name))
                .OrderBy(name => wanted.IndexOf(name))
                .ToArray();

            foreach (string name in names) {
                string path = Path.Combine(Program.RootDirectory, name) + ".temp.zip";
                log.Info("Downloading archive " + path);
                using (FileStream archive = new FileStream(path, FileMode.Create, FileAccess.Write)) {
                    yield return Download($"https://dev.azure.com/EverestAPI/Olympus/_apis/build/builds/{id}/artifacts?$format=zip&artifactName={name}", 0, archive);
                }
                log.Info("Checking archive " + path);
                using (FileStream file = new FileStream(path, FileMode.Open, FileAccess.Read))
                using (ZipArchive archive = new ZipArchive(file, ZipArchiveMode.Read)) {
                    // check integrity by "extracting the archive to /dev/null"
                    foreach (ZipArchiveEntry entry in archive.Entries) {
                        using (Stream compressed = entry.Open())
                        using (MemoryStream devnull = new MemoryStream()) {
                            compressed.CopyTo(devnull);
                        }
                    }
                }
            }

            foreach (string name in names) {
                string path = Path.Combine(Program.RootDirectory, name) + ".temp.zip";
                log.Info("Extracting archive " + path);
                using (FileStream file = new FileStream(path, FileMode.Open, FileAccess.Read))
                using (ZipArchive archive = new ZipArchive(file, ZipArchiveMode.Read)) {
                    yield return Unwrap(archive, name);
                }
                log.Info("Deleting archive " + path);
                File.Delete(path);
            }
        }

        public static IEnumerator Unwrap(ZipArchive wrap, string wrapName) {
            string prefix = wrapName + "/";
            foreach (ZipArchiveEntry entry in wrap.Entries) {
                string name = entry.FullName;
                if (string.IsNullOrEmpty(name) || name.EndsWith("/")) {
                    continue;
                }

                if (!string.IsNullOrEmpty(prefix)) {
                    if (!name.StartsWith(prefix)) {
                        continue;
                    }
                    name = name.Substring(prefix.Length);
                }

                switch (name) {
                    case "olympus.love":
                        yield return Status("Unpacking olympus.love", false, "download", false);
                        string to = Path.Combine(Program.RootDirectory, "olympus.new.love");
                        string toParent = Path.GetDirectoryName(to);
                        log.Debug($"{name} -> {to}");

                        if (!Directory.Exists(toParent)) {
                            Directory.CreateDirectory(toParent);
                        }

                        if (File.Exists(to)) {
                            File.Delete(to);
                        }

                        using (FileStream fs = File.OpenWrite(to))
                        using (Stream compressed = entry.Open()) {
                            compressed.CopyTo(fs);
                        }
                        break;

                    case "sharp.zip":
                        yield return Status("Unpacking sharp.zip", false, "download", false);
                        using (Stream zipStream = entry.Open())
                        using (ZipArchive zip = new ZipArchive(zipStream, ZipArchiveMode.Read)) {
                            yield return Unpack(zip, Path.Combine(Program.RootDirectory, "sharp.new"));
                        }
                        break;
                }
            }

            yield return Status($"Unwrapped {wrapName}.zip", 1f, "download", false);
        }

    }
}
