using Mono.Cecil;
using Mono.Cecil.Cil;
using Mono.Collections.Generic;
using MonoMod.Utils;
using System;
using System.IO;
using System.Linq;
using System.Reflection;

namespace Olympus {
    public class CmdGetVersionString : Cmd<string, string> {

        public override bool Taskable => true;

        public override string Run(string root) {
            Tuple<string, Version, Version> data = GetVersion(root);
            return data.Item1;
        }

        public static Tuple<string, Version, Version> GetVersion(string root) {
            if (File.Exists(Path.Combine(root, "Celeste.exe")) &&
                File.Exists(Path.Combine(root, "AppxManifest.xml")) &&
                File.Exists(Path.Combine(root, "xboxservices.config"))) {
                try {
                    using (File.Open(Path.Combine(root, "Celeste.exe"), FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
                        // no-op, just try to see if the file can be opened at all.
                    }
                } catch {
                    return new Tuple<string, Version, Version>("Unsupported version of Celeste.", null, null);
                }
            }

            try {
                string gamePath = Path.Combine(root, "Celeste.exe");

                // Use Celeste.dll if Celeste.exe is not a managed assembly
                try {
                    _ = AssemblyName.GetAssemblyName(gamePath);
                } catch (FileNotFoundException) {
                    gamePath = Path.Combine(root, "Celeste.dll");
                } catch (BadImageFormatException) {
                    gamePath = Path.Combine(root, "Celeste.dll");
                }

                using (ModuleDefinition game = ModuleDefinition.ReadModule(gamePath)) {
                    if (game.GetType("Celeste.Celeste") == null) {
                        return new Tuple<string, Version, Version>("Not Celeste!", null, null);
                    }

                    Version celesteVersion = getCelesteVersion(game);
                    string status = $"Celeste {celesteVersion}-{(game.AssemblyReferences.Any(r => r.Name == "FNA") ? "fna" : "xna")}";

                    Tuple<string, Version> everestVersion = getEverestVersion(game);
                    if (everestVersion != null) {
                        status = $"{status} + Everest {everestVersion.Item1}";
                    }

                    return new Tuple<string, Version, Version>(status, celesteVersion, everestVersion?.Item2);
                }

            } catch (Exception e) {
                return new Tuple<string, Version, Version>($"? - {e.Message}", null, null);
            }
        }

        private static Version getCelesteVersion(ModuleDefinition game) {
            // starting from version 1.5.0.0, the assembly version is correct, and the game reads its version from it.
            // before that, the assembly version was set to 1.0.0.0.
            if (game.Assembly.Name.Version != new Version(1, 0, 0, 0)) {
                return game.Assembly.Name.Version;
            }

            // Before 1.5.0.0, the actual version was hard-coded in the Celeste constructor.
            // So, we need to read the constructor and find the version!
            TypeDefinition t_Celeste = game.GetType("Celeste.Celeste");

            string versionString = null;
            int[] versionInts = null;

            MethodDefinition c_Celeste =
                t_Celeste.FindMethod("System.Void orig_ctor_Celeste()") ??
                t_Celeste.FindMethod("System.Void .ctor()");

            if ((c_Celeste != null) && c_Celeste.HasBody) {
                Collection<Instruction> instrs = c_Celeste.Body.Instructions;
                for (int instri = 0; instri < instrs.Count; instri++) {
                    Instruction instr = instrs[instri];
                    MethodReference c_Version = instr.Operand as MethodReference;
                    if ((instr.OpCode != OpCodes.Newobj) || (c_Version?.DeclaringType?.FullName != "System.Version")) {
                        continue;
                    }

                    // We're constructing a System.Version - check if all parameters are of type int.
                    bool c_Version_intsOnly = true;
                    foreach (ParameterReference param in c_Version.Parameters) {
                        if (param.ParameterType.MetadataType != MetadataType.Int32) {
                            c_Version_intsOnly = false;
                            break;
                        }
                    }

                    if (c_Version_intsOnly) {
                        // Assume that ldc.i4* instructions are right before the newobj.
                        versionInts = new int[c_Version.Parameters.Count];
                        for (int i = -versionInts.Length; i < 0; i++) {
                            versionInts[i + versionInts.Length] = instrs[i + instri].GetInt();
                        }
                    }

                    if ((c_Version.Parameters.Count == 1) && (c_Version.Parameters[0].ParameterType.MetadataType == MetadataType.String)) {
                        // Assume that a ldstr is right before the newobj.
                        versionString = instrs[instri - 1].Operand as string;
                    }

                    // Don't check any other instructions.
                    break;
                }
            }

            // Construct the version from our gathered data.
            Version version = new Version();
            if (versionString != null) {
                version = new Version(versionString);
            }
            if ((versionInts == null) || (versionInts.Length == 0)) {
                version = new Version();
            } else if (versionInts.Length == 2) {
                version = new Version(versionInts[0], versionInts[1]);
            } else if (versionInts.Length == 3) {
                version = new Version(versionInts[0], versionInts[1], versionInts[2]);
            } else if (versionInts.Length == 4) {
                version = new Version(versionInts[0], versionInts[1], versionInts[2], versionInts[3]);
            }
            return version;
        }

        private static Tuple<string, Version> getEverestVersion(ModuleDefinition game) {
            TypeDefinition t_Everest = game.GetType("Celeste.Mod.Everest");
            if (t_Everest != null) {
                // The first operation in .cctor is ldstr with the version string.
                string versionModStr = (string) t_Everest.FindMethod("System.Void .cctor()").Body.Instructions[0].Operand;
                int versionSplitIndex = versionModStr.IndexOf('-');
                if ((versionSplitIndex != -1) && Version.TryParse(versionModStr.Substring(0, versionSplitIndex), out Version versionMod)) {
                    return new Tuple<string, Version>(versionModStr, versionMod);
                }
            }
            return null;
        }
    }
}
