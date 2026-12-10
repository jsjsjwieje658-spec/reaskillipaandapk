// DetectSwizzling.java — find Objective-C method-swizzling sites in a Mach-O.
//
// Inspired by LaurieWired/iOS_Reverse_Engineering's SwizzlingDetector.py
// (Jython); re-implemented in Java/Ghidra-API and extended with reference
// printing, callsite function context and a CSV summary.
//
// USAGE: Open a Mach-O in Ghidra, then Window → Script Manager →
//        run DetectSwizzling.java. Or via headless:
//          analyzeHeadless <project> <name>
//             -import <macho>
//             -postScript DetectSwizzling.java
//             -scriptPath <path/to/this/script>
//
//@author iOS-RE-Skill (re-implemented from LaurieWired SwizzlingDetector.py)
//@category iOS
//@keybinding
//@menupath
//@toolbar

import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.listing.Function;
import ghidra.program.model.symbol.Reference;
import ghidra.program.model.symbol.ReferenceManager;
import ghidra.program.model.symbol.Symbol;
import ghidra.program.model.symbol.SymbolIterator;
import ghidra.program.model.symbol.SymbolTable;
import ghidra.program.model.symbol.SymbolType;

import java.io.File;
import java.io.FileWriter;
import java.io.PrintWriter;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

public class DetectSwizzling extends GhidraScript {

    private static final String[] SWIZZLING_APIS = {
        "method_exchangeImplementations",
        "method_setImplementation",
        "method_getImplementation",
        "class_getInstanceMethod",
        "class_getClassMethod",
        "class_replaceMethod",
        "class_addMethod"
    };

    @Override
    protected void run() throws Exception {
        SymbolTable st = currentProgram.getSymbolTable();
        ReferenceManager rm = currentProgram.getReferenceManager();

        Set<String> apis = new HashSet<>(Arrays.asList(SWIZZLING_APIS));
        List<Symbol> hits = new ArrayList<>();

        SymbolIterator it = st.getAllSymbols(true);
        while (it.hasNext() && !monitor.isCancelled()) {
            Symbol s = it.next();
            String name = s.getName();
            for (String api : apis) {
                if (name.contains(api)) { hits.add(s); break; }
            }
        }

        if (hits.isEmpty()) {
            println("[+] No Objective-C swizzling APIs referenced in this binary.");
            return;
        }

        File csv = new File(System.getProperty("java.io.tmpdir"),
                            currentProgram.getName() + ".swizzling.csv");
        try (PrintWriter pw = new PrintWriter(new FileWriter(csv))) {
            pw.println("api,api_address,call_site,enclosing_function");
            for (Symbol s : hits) {
                Address sym = s.getAddress();
                Reference[] refs = rm.getReferencesTo(sym);
                if (refs.length == 0) {
                    println(String.format("[?] %s @ %s referenced but no callers found",
                            s.getName(), sym));
                    continue;
                }
                println(String.format("[+] %s @ %s — %d call site(s):",
                        s.getName(), sym, refs.length));
                for (Reference r : refs) {
                    Address from = r.getFromAddress();
                    Function caller = getFunctionContaining(from);
                    String callerName = caller == null ? "<no-fn>" : caller.getName();
                    println(String.format("       %s   (in %s)", from, callerName));
                    pw.printf("%s,%s,%s,%s%n",
                              s.getName(), sym, from, callerName);
                }
            }
        }
        println("[+] CSV written: " + csv.getAbsolutePath());
        println("[+] Detected swizzling at " + hits.size() + " API import(s).");
    }
}
