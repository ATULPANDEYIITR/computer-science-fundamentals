"use strict";

/**
 * Relational Database Normalization Analyzer.
 * Supports functional dependencies, candidate keys, 1NF, 2NF, 3NF and BCNF.
 * Run with: node normalization.js
 */

const readline = require("node:readline");

const MAX_ATTRIBUTES = 20;
const IDENTIFIER = /^[A-Za-z_][A-Za-z0-9_]*$/;

class NormalizationAnalyzer {
    constructor(attributes, dependencies, atomic = true) {
        this.attributes = [...attributes];
        this.attributeSet = new Set(attributes);
        this.dependencies = dependencies;
        this.atomic = atomic;

        if (attributes.length === 0 || attributes.length > MAX_ATTRIBUTES) {
            throw new Error(`Attribute count must be between 1 and ${MAX_ATTRIBUTES}.`);
        }

        if (this.attributeSet.size !== attributes.length) {
            throw new Error("Duplicate attributes are not allowed.");
        }

        for (const attribute of attributes) {
            if (!IDENTIFIER.test(attribute)) {
                throw new Error(`Invalid attribute: ${attribute}`);
            }
        }

        for (const { lhs, rhs } of dependencies) {
            if (lhs.size === 0 || rhs.size === 0) {
                throw new Error("Empty functional dependency sides are invalid.");
            }

            for (const attribute of [...lhs, ...rhs]) {
                if (!this.attributeSet.has(attribute)) {
                    throw new Error(`Unknown attribute: ${attribute}`);
                }
            }
        }
    }

    closure(attributes) {
        const result = new Set(attributes);
        let changed = true;

        while (changed) {
            changed = false;

            for (const { lhs, rhs } of this.dependencies) {
                if ([...lhs].every(attribute => result.has(attribute))) {
                    for (const attribute of rhs) {
                        if (!result.has(attribute)) {
                            result.add(attribute);
                            changed = true;
                        }
                    }
                }
            }
        }

        return result;
    }

    candidateKeys() {
        const keys = [];
        const attributes = this.attributes;

        function generate(start, current, targetSize) {
            if (current.length === targetSize) {
                const candidate = new Set(current);

                if (keys.some(key =>
                    [...key].every(attribute => candidate.has(attribute))
                )) {
                    return;
                }

                const closure = this.closure(candidate);

                if (closure.size === this.attributeSet.size) {
                    keys.push(candidate);
                }

                return;
            }

            for (let i = start; i <= attributes.length -
                (targetSize - current.length); i++) {
                current.push(attributes[i]);
                generate.call(this, i + 1, current, targetSize);
                current.pop();
            }
        }

        for (let size = 1; size <= attributes.length; size++) {
            generate.call(this, 0, [], size);
        }

        return keys;
    }

    analyze() {
        const keys = this.candidateKeys();

        if (keys.length === 0) {
            throw new Error("No candidate key identified.");
        }

        const prime = new Set(keys.flatMap(key => [...key]));
        const violations = {
            "2NF": [],
            "3NF": [],
            "BCNF": []
        };

        for (const { lhs, rhs } of this.dependencies) {
            const isSuperkey =
                this.closure(lhs).size === this.attributeSet.size;

            for (const attribute of rhs) {
                if (
                    !isSuperkey &&
                    !prime.has(attribute) &&
                    keys.some(key =>
                        key.size < lhs.size &&
                        [...key].every(item => lhs.has(item))
                    )
                ) {
                    violations["2NF"].push([lhs, attribute]);
                }

                if (!isSuperkey && !prime.has(attribute)) {
                    violations["3NF"].push([lhs, attribute]);
                }

                if (!isSuperkey) {
                    violations["BCNF"].push([lhs, attribute]);
                }
            }
        }

        const nf = {
            "1NF": this.atomic,
            "2NF": this.atomic && violations["2NF"].length === 0,
            "3NF": this.atomic && violations["2NF"].length === 0
                && violations["3NF"].length === 0,
            "BCNF": this.atomic && violations["2NF"].length === 0
                && violations["3NF"].length === 0
                && violations["BCNF"].length === 0
        };

        return { keys, prime, violations, nf };
    }
}

function parseAttributes(value) {
    const attributes = value.split(",").map(item => item.trim());

    if (attributes.some(item => !item)) {
        throw new Error("Empty attribute name.");
    }

    return attributes;
}

function parseDependency(value, known) {
    const parts = value.split("->");

    if (parts.length !== 2) {
        throw new Error("Use the format A,B -> C.");
    }

    const lhs = new Set(parseAttributes(parts[0]));
    const rhs = new Set(parseAttributes(parts[1]));

    for (const attribute of [...lhs, ...rhs]) {
        if (!known.has(attribute)) {
            throw new Error(`Unknown attribute: ${attribute}`);
        }
    }

    return { lhs, rhs };
}

function formatAttributes(attributes) {
    return `{${[...attributes].sort().join(", ")}}`;
}

async function main() {
    const rl = readline.createInterface({
        input: process.stdin,
        output: process.stdout
    });

    const ask = question => new Promise((resolve, reject) => {
        rl.question(question, answer => resolve(answer));
        rl.once("close", () => reject(new Error("Input ended unexpectedly.")));
    });

    try {
        console.log("RELATIONAL DATABASE NORMALIZATION ANALYZER");
        console.log("============================================");

        const attributes = parseAttributes(
            await ask("Enter relation attributes: ")
        );

        const atomicAnswer = (await ask(
            "Are all attribute values atomic? (yes/no): "
        )).trim().toLowerCase();

        if (!["yes", "no", "y", "n"].includes(atomicAnswer)) {
            throw new Error("Enter yes or no.");
        }

        const atomic = ["yes", "y"].includes(atomicAnswer);

        const count = Number(
            (await ask("Number of functional dependencies: ")).trim()
        );

        if (!Number.isInteger(count) || count < 0 || count > 1000) {
            throw new Error("Dependency count must be between 0 and 1000.");
        }

        const known = new Set(attributes);
        const dependencies = [];

        for (let i = 0; i < count; i++) {
            const input = await ask(`FD ${i + 1} (A,B -> C): `);
            dependencies.push(parseDependency(input, known));
        }

        const analyzer = new NormalizationAnalyzer(
            attributes, dependencies, atomic
        );

        const result = analyzer.analyze();

        console.log("\nFUNCTIONAL DEPENDENCIES");

        for (const { lhs, rhs } of dependencies) {
            console.log(`${formatAttributes(lhs)} -> ${formatAttributes(rhs)}`);
        }

        console.log("\nCANDIDATE KEYS");

        result.keys.forEach(key => console.log(formatAttributes(key)));

        console.log("\nPRIME ATTRIBUTES");
        console.log(formatAttributes(result.prime));

        console.log("\nNORMAL FORMS");

        for (const [name, satisfied] of Object.entries(result.nf)) {
            console.log(`${name}: ${satisfied ? "SATISFIED" : "NOT SATISFIED"}`);
        }

        console.log("\nVIOLATIONS");

        for (const [name, violations] of Object.entries(result.violations)) {
            console.log(`\n${name}:`);

            if (violations.length === 0) {
                console.log("No violations detected.");
            } else {
                for (const [lhs, attribute] of violations) {
                    console.log(`${formatAttributes(lhs)} -> ${attribute}`);
                }
            }
        }

        const highest = ["BCNF", "3NF", "2NF", "1NF"].find(
            name => result.nf[name]
        ) || "None";

        console.log(`\nHighest satisfied normal form: ${highest}`);

    } catch (error) {
        console.error(`Error: ${error.message}`);
        process.exitCode = 1;
    } finally {
        rl.close();
    }
}

main();
