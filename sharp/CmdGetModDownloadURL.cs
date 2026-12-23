using System;
using System.Collections.Generic;
using System.Net.Http;
using static Olympus.CmdUpdateAllMods;

namespace Olympus {
    public class CmdLoadModDatabase : Cmd<bool, bool> {
        private static Dictionary<string, Tuple<string, string>> modDatabase;
        public static Dictionary<string, Tuple<string, string>> Get(bool apiMirror) {
            if (modDatabase != null) {
                return modDatabase;
            }

            string url = GetModUpdaterDatabaseUrl(apiMirror);
            using (HttpClient wc = new HttpClientWithCompressionSupport()) {
                string yamlData = wc.GetStringAsync(url).Result;
                Dictionary<string, ModUpdateInfo> updateCatalog = YamlHelper.Deserializer.Deserialize<Dictionary<string, ModUpdateInfo>>(yamlData);

                Dictionary<string, Tuple<string, string>> mapped = new Dictionary<string, Tuple<string, string>>();
                foreach (KeyValuePair<string, ModUpdateInfo> entry in updateCatalog) {
                    mapped[entry.Key] = new Tuple<string, string>(entry.Value.URL, entry.Value.MirrorName);
                }
                modDatabase = mapped;
                return modDatabase;
            }
        }
        public override bool Run(bool apiMirror) {
            Get(apiMirror);
            return true;
        }
    }

    public class CmdGetModDownloadURL : Cmd<string, bool, Tuple<string, string>> {
        public override Tuple<string, string> Run(string modName, bool apiMirror) {
            if (CmdLoadModDatabase.Get(apiMirror).TryGetValue(modName, out Tuple<string, string> result)) {
                return result;
            }
            return new Tuple<string, string>(null, null);
        }
    }
}
