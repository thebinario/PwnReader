-- Vulnerability taxonomy used by the weakness (CWE) and category filters.
--
-- Source of the names: HackerOne's own `cwe` field values as seen in the public Hacktivity index.
-- Candidates came from the reddelexc/hackerone-reports data set and EVERY name below was verified
-- against the live index on 2026-12-06 (each returned results for `cwe:"<name>"`).
-- HackerOne exposes weakness *names* only (CWE classes, no numeric ids), so filters match by name.
-- Names are also the whitelist that keeps arbitrary text out of the search query.
--
-- Category grouping is PwnReader's own editorial layer over those names.
local Taxonomy = {}

Taxonomy.categories = {
    { id = "xss", label = "Cross-Site Scripting", weaknesses = {
        "Cross-site Scripting (XSS) - Generic", "Cross-site Scripting (XSS) - Reflected",
        "Cross-site Scripting (XSS) - Stored", "Cross-site Scripting (XSS) - DOM",
        "Improper Neutralization of Script-Related HTML Tags in a Web Page (Basic XSS)" } },
    { id = "injection", label = "Injection", weaknesses = {
        "SQL Injection", "Code Injection", "Command Injection - Generic", "OS Command Injection",
        "CRLF Injection", "Resource Injection", "XML External Entities (XXE)",
        "HTTP Response Splitting", "Remote File Inclusion" } },
    { id = "access", label = "Access Control & Authorization", weaknesses = {
        "Improper Access Control - Generic", "Insecure Direct Object Reference (IDOR)",
        "Privilege Escalation", "Improper Authorization",
        "Client-Side Enforcement of Server-Side Security" } },
    { id = "auth", label = "Authentication & Sessions", weaknesses = {
        "Improper Authentication - Generic", "Improper Restriction of Authentication Attempts",
        "Insufficient Session Expiration", "Authentication Bypass Using an Alternate Path or Channel",
        "Authentication Bypass by Primary Weakness", "Session Fixation",
        "Insufficiently Protected Credentials" } },
    { id = "forgery", label = "Request Forgery & Redirects", weaknesses = {
        "Cross-Site Request Forgery (CSRF)", "Server-Side Request Forgery (SSRF)", "Open Redirect",
        "UI Redressing (Clickjacking)", "HTTP Request Smuggling" } },
    { id = "disclosure", label = "Information Disclosure & Privacy", weaknesses = {
        "Information Disclosure", "Information Exposure Through an Error Message",
        "Information Exposure Through Directory Listing", "Information Exposure Through Debug Information",
        "Information Exposure Through Sent Data", "Privacy Violation",
        "Cleartext Storage of Sensitive Information", "Cleartext Transmission of Sensitive Information",
        "Insecure Storage of Sensitive Information" } },
    { id = "memory", label = "Memory Safety", weaknesses = {
        "Memory Corruption - Generic", "Use After Free", "Buffer Over-read", "Classic Buffer Overflow",
        "Heap Overflow", "Out-of-bounds Read", "NULL Pointer Dereference", "Stack Overflow",
        "Integer Overflow", "Double Free", "Array Index Underflow" } },
    { id = "crypto", label = "Cryptography & Transport", weaknesses = {
        "Cryptographic Issues - Generic", "Improper Certificate Validation", "Man-in-the-Middle" } },
    { id = "logic", label = "Logic, Races & Resources", weaknesses = {
        "Business Logic Errors", "Uncontrolled Resource Consumption",
        "Allocation of Resources Without Limits or Throttling",
        "Time-of-check Time-of-use (TOCTOU) Race Condition",
        "Concurrent Execution using Shared Resource with Improper Synchronization ('Race Condition')",
        "Modification of Assumed-Immutable Data (MAID)" } },
    { id = "files", label = "Files & Deserialization", weaknesses = {
        "Path Traversal", "Deserialization of Untrusted Data" } },
    { id = "design", label = "Design, Configuration & Other", weaknesses = {
        "Violation of Secure Design Principles", "Misconfiguration", "Improper Input Validation",
        "Insufficient Logging", "Phishing" } },
}

-- Derived indexes (built once at load).
Taxonomy.weakness_set = {}
Taxonomy.weaknesses = {}
Taxonomy.category_by_id = {}
for _, cat in ipairs(Taxonomy.categories) do
    Taxonomy.category_by_id[cat.id] = cat
    for _, name in ipairs(cat.weaknesses) do
        assert(not Taxonomy.weakness_set[name], "duplicate weakness in taxonomy: " .. name)
        Taxonomy.weakness_set[name] = cat.id
        Taxonomy.weaknesses[#Taxonomy.weaknesses + 1] = name
    end
end
table.sort(Taxonomy.weaknesses)

return Taxonomy
