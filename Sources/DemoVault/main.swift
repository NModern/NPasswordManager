import Foundation
import KdbxKit

// Builds the demo vault shipped in docs/demo/Demo.kdbx. Everything in it is invented: the
// persona is "Alex Morgan", e-mail addresses are @example.com, and the passwords are made up
// (some deliberately weak or reused so the strength meter has something to show).
//
//   swift run DemoVault                 writes docs/demo/Demo.kdbx
//   swift run DemoVault path/to/out.kdbx

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/demo/Demo.kdbx"
let demoPassword = "demo"

let now = Date()
func daysAgo(_ n: Int) -> Date { now.addingTimeInterval(-Double(n) * 86_400) }
func daysAhead(_ n: Int) -> Date { now.addingTimeInterval(Double(n) * 86_400) }

let db = KdbxDatabase.newDatabase(name: "Demo Vault")
// Light key-derivation settings so the demo unlocks in a moment.
var settings = db.settings
settings.argon2Iterations = 2
settings.argon2MemoryMiB = 16
settings.argon2Parallelism = 2
try db.apply(settings)

@discardableResult
func add(
    _ group: Group, _ title: String, user: String = "", password: String = "", url: String = "",
    notes: String = "", tags: [String] = [], created: Int = 400, modified: Int = 30
) -> Entry {
    let e = Entry.newBlank()
    e.title = title
    e.username = user
    e.password = password
    e.url = url
    e.notes = notes
    e.tags = tags
    e.times.creation = daysAgo(created)
    e.times.lastModification = daysAgo(modified)
    e.times.lastAccess = daysAgo(max(modified / 3, 0))
    group.entries.append(e)
    return e
}

/// Earlier passwords, oldest first, filed as history versions.
func addVersions(_ e: Entry, _ versions: [(daysAgo: Int, password: String, url: String?)]) {
    for version in versions {
        let snapshot = e.historySnapshot()
        snapshot.password = version.password
        if let url = version.url { snapshot.url = url }
        snapshot.times.lastModification = daysAgo(version.daysAgo)
        e.addHistory(snapshot, maxItems: 10)
    }
}

func folder(_ parent: Group, _ name: String, notes: String = "", expanded: Bool = true) -> Group {
    let g = Group(name: name, isExpanded: expanded)
    g.notes = notes
    parent.groups.append(g)
    return g
}

let root = db.rootGroup

// MARK: Personal
let personal = folder(root, "Personal", notes: "Everyday accounts.")
let email = folder(personal, "Email")
let social = folder(personal, "Social")
let shopping = folder(personal, "Shopping")
let home = folder(personal, "Home & Streaming")

add(email, "Fastmail", user: "alex.morgan@example.com", password: "Rk9#vTq2!mLw8Zx4", url: "https://app.fastmail.com", notes: "Main mailbox. Aliases: alex@example.com, billing@example.com.", tags: ["email", "important"], created: 900, modified: 60)
add(email, "Gmail (old)", user: "alex.morgan.1984@example.com", password: "summer2019", url: "https://mail.google.com", notes: "Kept only for old receipts.", tags: ["email"], created: 2000, modified: 700)
add(email, "Proton Mail", user: "alexm@example.com", password: "tN4$gHy7&pQe2Vb9wK", url: "https://account.proton.me", tags: ["email"], created: 500, modified: 90)

let mastodon = add(social, "Mastodon", user: "alex@example.social", password: "Blue-Heron-Walk-Quietly-42", url: "https://example.social", tags: ["social"], created: 600, modified: 20)
mastodon.notes = "Passphrase style password."
add(social, "Reddit", user: "alex_morgan_demo", password: "Summer2024!", url: "https://www.reddit.com", tags: ["social"], created: 700, modified: 45)
add(social, "LinkedIn", user: "alex.morgan@example.com", password: "Summer2024!", url: "https://www.linkedin.com", notes: "Same password as Reddit: flagged by the strength check.", tags: ["social", "work"], created: 1200, modified: 45)

let amazon = add(shopping, "Amazon", user: "alex.morgan@example.com", password: "Xp3!wRz8@kLm5Qa7", url: "https://www.amazon.com", tags: ["shopping"], created: 1500, modified: 15)
add(shopping, "IKEA Family", user: "alex.morgan@example.com", password: "ikea1234", url: "https://www.ikea.com", notes: "Weak password: easy to improve.", tags: ["shopping"], created: 800, modified: 400)
add(shopping, "eBay", user: "alex_m_deals", password: "Qy6$Dn2!hVt9Rc4X", url: "https://www.ebay.com", tags: ["shopping"], created: 1800, modified: 120)
_ = amazon

let netflix = add(home, "Netflix", user: "alex.morgan@example.com", password: "password123", url: "https://www.netflix.com", notes: "Shared with the household.", tags: ["streaming"], created: 1000, modified: 500)
_ = netflix
add(home, "Spotify", user: "alexm", password: "Vb8@Hs3#Zk6!Lp1T", url: "https://accounts.spotify.com", tags: ["streaming"], created: 1100, modified: 200)
let router = add(home, "Home router", user: "admin", password: "Fj2&Gc7!Wn4$Rb9m", url: "http://192.168.1.1", notes: "Model: Example AX-3000. Guest Wi-Fi password is in the entry below.", tags: ["network"], created: 700, modified: 150)
_ = router
let wifi = add(home, "Wi-Fi: Guest network", user: "GuestNet", password: "welcome-to-alexs-place", notes: "Printed on the card by the door.", tags: ["network"], created: 300, modified: 300)
wifi.times.expires = true
wifi.times.expiry = daysAhead(25)   // expiring soon

// MARK: Work
let work = folder(root, "Work", notes: "Accounts for Example Corp and side projects.")
let dev = folder(work, "Development")
let servers = folder(work, "Servers", expanded: false)
let office = folder(work, "Office")

let github = add(dev, "GitHub", user: "alexmorgan-dev", password: "Mh5!tRe9$Yq3Wz7K", url: "https://github.com/login", notes: "Two-factor is on; recovery codes are attached.", tags: ["dev", "work"], created: 1400, modified: 10)
github.addCustomField(key: "2FA recovery email", value: "alex.morgan@example.com")
github.addCustomField(key: "otp", value: "otpauth://totp/GitHub:alexmorgan-dev?secret=JBSWY3DPEHPK3PXP&issuer=GitHub", isProtected: true)
github.autoType.associations.append(AutoTypeAssociation(window: "*GitHub*", sequence: "{USERNAME}{TAB}{PASSWORD}{ENTER}"))
_ = db.addAttachment(to: github, name: "github-recovery-codes.txt", data: Data("""
    Demo recovery codes (not real)
    1f3a9-b2c7d
    8e4d1-0a6bf
    c92b7-5d3e8
    47a0e-9f1c2
    """.utf8))
addVersions(github, [
    (420, "gh-Alex-2023!", nil),
    (180, "Nw7#kLp2$Vb5Xz9Q", nil),
])

let gitlab = add(dev, "GitLab", user: "alexmorgan-dev", password: "Dz4$Hn8!Tc2&Yv6R", url: "https://gitlab.com/users/sign_in", tags: ["dev"], created: 900, modified: 70)
_ = gitlab
let aws = add(dev, "AWS Console", user: "alex.morgan@example.com", password: "Ue9&Pk3!Wm7$Bz2L", url: "https://console.aws.amazon.com", notes: "Production account. Use the MFA device before changing anything.", tags: ["dev", "work", "important"], created: 1000, modified: 25)
aws.addCustomField(key: "Account ID", value: "123456789012")
aws.addCustomField(key: "MFA device", value: "Authenticator app on work phone")
let npm = add(dev, "npm", user: "alexmorgan-dev", password: "npm-publish-2022", url: "https://www.npmjs.com", tags: ["dev"], created: 1300, modified: 600)
_ = npm
add(dev, "Docker Hub", user: "alexmorgan", password: "Gt6!Rv9$Nx3&Ke5W", url: "https://hub.docker.com", tags: ["dev"], created: 700, modified: 100)

let prodDB = add(servers, "prod-db-01 (SSH)", user: "deploy", password: "Lq3@Yw8#Hd5!Zt1C", url: "ssh://prod-db-01.example.com", notes: "Jump through bastion.example.com first.\nRotate the password every 90 days.", tags: ["server", "work"], created: 500, modified: 80)
_ = prodDB
add(servers, "staging-web (SSH)", user: "ubuntu", password: "Bs7$Mn2!Qk9&Fj4V", url: "ssh://staging.example.com", tags: ["server"], created: 400, modified: 33)
add(servers, "Grafana", user: "admin", password: "Hc5!Vp8$Zr3@Tx6N", url: "https://grafana.example.com", tags: ["server", "monitoring"], created: 350, modified: 12)

add(office, "Payroll portal", user: "AMorgan", password: "Kw2#Dg9!Sn6$Ph4M", url: "https://payroll.example.com", tags: ["work"], created: 1100, modified: 200)
add(office, "Expense reports", user: "alex.morgan", password: "Xe8$Rj3!Vb5&Cn7Y", url: "https://expenses.example.com", tags: ["work"], created: 1100, modified: 55)
add(office, "VPN", user: "amorgan", password: "Tz6&Qm4!Lw9$Gd2F", url: "https://vpn.example.com", notes: "Choose profile \"EU-West\".", tags: ["work", "network"], created: 800, modified: 18)

// MARK: Finance
let finance = folder(root, "Finance", notes: "Banks, cards and payments.")
add(finance, "Example Bank", user: "alex.morgan", password: "Pn4!Jc8$Wt2&Vh6Z", url: "https://online.examplebank.com", notes: "Customer number 0042 1337.", tags: ["bank", "important"], created: 2500, modified: 40)
let savings = add(finance, "Example Credit Union", user: "amorgan", password: "Rd9$Fg3!Yk5&Lb7Q", url: "https://www.examplecu.org", tags: ["bank"], created: 1900, modified: 300)
_ = savings
add(finance, "PayPal", user: "alex.morgan@example.com", password: "Cx7!Hw2$Mn8&Zs5B", url: "https://www.paypal.com", tags: ["payments"], created: 2000, modified: 95)
let visa = add(finance, "Visa ending 4242", user: "Alex Morgan", password: "1234", url: "", notes: "Demo card number only. Card expired; replacement is on its way.", tags: ["card"], created: 1500, modified: 400)
visa.addCustomField(key: "Card number", value: "4242 4242 4242 4242", isProtected: true)
visa.addCustomField(key: "Expiry", value: "01/25")
visa.times.expires = true
visa.times.expiry = Date(timeIntervalSince1970: 1_738_281_600) // 31 Jan 2025: already past

// MARK: Travel
let travel = folder(root, "Travel", expanded: false)
let airline = add(travel, "Skyline Air", user: "alex.morgan@example.com", password: "Jv5#Bn9!Ts3$Qx7D", url: "https://www.skylineair.example.com", notes: "Gold tier.", tags: ["travel"], created: 1300, modified: 22)
airline.addCustomField(key: "Frequent flyer number", value: "SKY 0042 7788")
add(travel, "Booking.com", user: "alex.morgan@example.com", password: "Yh3$Pw6!Lk8&Rm2C", url: "https://www.booking.com", tags: ["travel"], created: 1700, modified: 130)
add(travel, "Passport (demo)", user: "Alex Morgan", password: "", notes: "Number X1234567, expires 2031-04-12. Fictional.", tags: ["id"], created: 1000, modified: 1000)

// MARK: Recycle bin
let oldForum = add(personal, "Old forum account", user: "alex_forum", password: "letmein", url: "https://forum.example.com", tags: ["old"], created: 3000, modified: 1500)
let oldShop = add(personal, "Closed shop", user: "alex.morgan@example.com", password: "shop-2016", url: "https://shop.example.com", tags: ["old"], created: 3100, modified: 1600)
db.delete(oldForum)
db.delete(oldShop)

// MARK: Save and verify
let url = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
try db.save(to: url, password: demoPassword)

let check = try KdbxDatabase.open(url: url, password: demoPassword)
let entries = check.rootGroup.allEntriesRecursive
precondition(entries.count == db.rootGroup.allEntriesRecursive.count, "entry count changed on reopen")
precondition(check.rootGroup.allEntriesRecursive.contains { $0.title == "GitHub" && $0.history.count == 2 && $0.attachments.count == 1 }, "GitHub entry did not round-trip")
print("Wrote \(url.path): \(entries.count) entries, \(check.rootGroup.groups.count) top-level folders, master password \"\(demoPassword)\".")
