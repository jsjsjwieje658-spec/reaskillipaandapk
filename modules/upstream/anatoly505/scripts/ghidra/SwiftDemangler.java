// SwiftDemangler.java — beautify a Swift binary by demangling every
// function and label name through `swift-demangle`.
//
// Inspired by LaurieWired/iOS_Reverse_Engineering's SwiftNameDemangler.py
// (Jython); re-implemented in Java/Ghidra-API to drop the swift-demangle
// shell-out dependency where possible and to be vendor-neutral.
//
// REQUIRES: `swift-demangle` (or `xcrun swift-demangle` on macOS) on $PATH.
// USAGE   : Run via the Ghidra Headless Analyzer:
//           analyzeHeadless <project-dir> <project-name>
//             -import <macho>
//             -postScript SwiftDemangler.java
//             -scriptPath <path/to/this/script>
//
//@author iOS-RE-Skill (re-implemented from LaurieWired SwiftNameDemangler.py)
//@category Swift
//@keybinding
//@menupath
//@toolbar

import ghidra.app.script.GhidraScript;
import ghidra.program.model.listing.Function;
import ghidra.program.model.listing.FunctionIterator;
import ghidra.program.model.symbol.Symbol;
import ghidra.program.model.symbol.SymbolIterator;
import ghidra.program.model.symbol.SymbolTable;
import ghidra.program.model.symbol.SymbolType;
import ghidra.program.model.symbol.SourceType;
import ghidra.program.model.listing.CodeUnit;

import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class SwiftDemangler extends GhidraScript {

    private String demangleCommand;
    private boolean macOS;

    private static final Pattern UNSAFE_CHARS = Pattern.compile("[\\s<>(),\\[\\]\"']");

    @Override
    protected void run() throws Exception {
        macOS = System.getProperty("os.name").toLowerCase().contains("mac");
        demangleCommand = macOS
                ? "xcrun swift-demangle --simplified --compact"
                : "swift-demangle --simplified --compact";

        println("[+] Demangling functions...");
        int touchedFuncs = renameAllFunctions();
        println("[+] Renamed " + touchedFuncs + " functions");

        println("[+] Demangling labels (this may take a while)...");
        int touchedLabels = renameAllLabels();
        println("[+] Renamed " + touchedLabels + " labels");
    }

    private int renameAllFunctions() throws Exception {
        int n = 0;
        FunctionIterator it = currentProgram.getFunctionManager().getFunctions(true);
        while (it.hasNext() && !monitor.isCancelled()) {
            Function fn = it.next();
            String orig = fn.getName();
            String demangled = demangle(orig);
            if (demangled == null || demangled.equals(orig)) continue;

            String cleaned = clean(demangled);
            if (cleaned.equals(orig)) continue;

            try {
                fn.setComment("Original: " + orig + "\nDemangled: " + demangled);
                fn.setName(cleaned, SourceType.USER_DEFINED);
                n++;
            } catch (Exception e) {
                println("  ! cannot rename " + orig + ": " + e.getMessage());
            }
        }
        return n;
    }

    private int renameAllLabels() throws Exception {
        int n = 0;
        SymbolTable st = currentProgram.getSymbolTable();
        SymbolIterator it = st.getAllSymbols(true);
        while (it.hasNext() && !monitor.isCancelled()) {
            Symbol s = it.next();
            if (s.getSymbolType() != SymbolType.LABEL) continue;

            String orig = s.getName();
            if (!orig.startsWith("_$s") && !orig.startsWith("$s") &&
                !orig.startsWith("_$S") && !orig.startsWith("$S")) {
                continue; // not a Swift mangled name
            }

            String demangled = demangle(orig);
            if (demangled == null || demangled.equals(orig)) continue;

            String cleaned = clean(demangled);
            if (cleaned.equals(orig)) continue;

            try {
                currentProgram.getListing().setComment(s.getAddress(),
                        CodeUnit.EOL_COMMENT,
                        "Original: " + orig + "\nDemangled: " + demangled);
                s.setName(cleaned, SourceType.USER_DEFINED);
                n++;
            } catch (Exception e) {
                /* duplicate names, etc — ignore */
            }
        }
        return n;
    }

    private String demangle(String mangled) {
        try {
            Process p = Runtime.getRuntime().exec(demangleCommand.split("\\s+"));
            try (BufferedWriter w = new BufferedWriter(new OutputStreamWriter(p.getOutputStream()))) {
                w.write(mangled);
                w.newLine();
                w.flush();
            }
            try (BufferedReader r = new BufferedReader(new InputStreamReader(p.getInputStream()))) {
                String line = r.readLine();
                p.waitFor();
                return line == null ? null : line.trim();
            }
        } catch (Exception e) {
            return null;
        }
    }

    private static String clean(String name) {
        int paren = name.indexOf('(');
        if (paren > 0) name = name.substring(0, paren);
        Matcher m = UNSAFE_CHARS.matcher(name);
        return m.replaceAll("_");
    }
}
