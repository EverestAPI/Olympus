using Newtonsoft.Json.Linq;
using System;
using System.Net.Http;

namespace Olympus {
    public class CmdGetLoennLatestVersion : Cmd<bool, Tuple<string, string>> {
        private static readonly Logger log = new Logger(nameof(CmdGetLoennLatestVersion));

        public override bool Taskable => true;

        public override Tuple<string, string> Run(bool apiMirror) {
            try {
                using (HttpClient client = new HttpClientWithCompressionSupport()) {
                    string json = client.GetStringAsync(
                        apiMirror ? "https://everestapi.github.io/updatermirror/loenn_versions.json" : "https://maddie480.ovh/celeste/loenn-versions"
                    ).Result;
                    JObject latestVersion = (JObject) JToken.Parse(json);
                    return new Tuple<string, string>((string) latestVersion["tag_name"], GetDownloadLink((JArray) latestVersion["assets"]));
                }
            } catch (Exception ex) {
                log.Warning("Error while checking Loenn version: " + ex);
                return new Tuple<string, string>("unknown", "");
            }
        }

        private static string GetDownloadLink(JArray assets) {
#if WIN32
            const string wantedSuffix = "-windows.zip";
#else
#if !MACOS
            const string wantedSuffix = "-linux.zip";
#else
            const string wantedSuffix = "-macos.app.zip";
#endif
#endif

            foreach (JToken artifact in assets) {
                string url = (string) (artifact as JObject)["browser_download_url"];
                if (url.EndsWith(wantedSuffix)) {
                    return url;
                }
            }

            log.Warning("Loenn artifact not found");
            return "";
        }
    }
}
