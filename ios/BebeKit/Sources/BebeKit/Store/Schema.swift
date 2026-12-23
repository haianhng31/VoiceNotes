import Foundation
import GRDB

enum Schema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE days (
                    date           TEXT PRIMARY KEY NOT NULL,
                    mood           INTEGER NOT NULL,
                    note           TEXT NOT NULL DEFAULT '',
                    highlighted    INTEGER NOT NULL DEFAULT 0,
                    search_text    TEXT NOT NULL DEFAULT '',
                    embedded_model TEXT,
                    modified       REAL NOT NULL
                );

                CREATE INDEX days_by_embedding ON days(embedded_model, modified);
                CREATE INDEX days_highlighted ON days(date) WHERE highlighted = 1;

                CREATE TABLE activities (
                    id       INTEGER PRIMARY KEY AUTOINCREMENT,
                    name     TEXT NOT NULL UNIQUE,
                    icon     TEXT NOT NULL,
                    position INTEGER NOT NULL,
                    hidden   INTEGER NOT NULL DEFAULT 0
                );

                CREATE TABLE day_activities (
                    date        TEXT NOT NULL REFERENCES days(date) ON DELETE CASCADE,
                    activity_id INTEGER NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
                    kind        INTEGER NOT NULL DEFAULT 0,
                    PRIMARY KEY (date, activity_id)
                );

                CREATE TABLE vectors (
                    id          INTEGER PRIMARY KEY,
                    date        TEXT NOT NULL REFERENCES days(date) ON DELETE CASCADE,
                    position    INTEGER NOT NULL,
                    model       TEXT NOT NULL,
                    start       INTEGER NOT NULL,
                    end         INTEGER NOT NULL,
                    fingerprint BLOB NOT NULL,
                    vector      BLOB NOT NULL,
                    UNIQUE (date, position)
                );

                CREATE VIRTUAL TABLE days_fts USING fts5(
                    search_text,
                    content='days', content_rowid='rowid',
                    tokenize='unicode61 remove_diacritics 2', prefix='2 3'
                );

                CREATE TRIGGER days_fts_insert AFTER INSERT ON days BEGIN
                    INSERT INTO days_fts(rowid, search_text) VALUES (new.rowid, new.search_text);
                END;

                CREATE TRIGGER days_fts_update AFTER UPDATE OF search_text ON days
                WHEN old.search_text IS NOT new.search_text BEGIN
                    INSERT INTO days_fts(days_fts, rowid, search_text) VALUES ('delete', old.rowid, old.search_text);
                    INSERT INTO days_fts(rowid, search_text) VALUES (new.rowid, new.search_text);
                END;

                CREATE TRIGGER days_fts_delete AFTER DELETE ON days BEGIN
                    INSERT INTO days_fts(days_fts, rowid, search_text) VALUES ('delete', old.rowid, old.search_text);
                END;
                """)
        }
        migrator.registerMigration("v2-auto-tag") { db in
            try db.execute(sql: "ALTER TABLE days ADD COLUMN auto_tagged INTEGER NOT NULL DEFAULT 0")
        }
        migrator.registerMigration("v3-remove-auto-tag") { db in
            // Auto-tagging was removed: drop suggestions and rejections, keep the user's own picks.
            try db.execute(sql: "DELETE FROM day_activities WHERE kind != 0")
        }
        migrator.registerMigration("v4-photos") { db in
            try db.execute(sql: """
                CREATE TABLE photos (
                    id       INTEGER PRIMARY KEY,
                    date     TEXT NOT NULL REFERENCES days(date) ON DELETE CASCADE,
                    position INTEGER NOT NULL,
                    filename TEXT NOT NULL UNIQUE
                );
                CREATE INDEX photos_by_date ON photos(date, position);
                """)
        }
        migrator.registerMigration("v5-habits") { db in
            try db.execute(sql: """
                CREATE TABLE habits (
                    id       INTEGER PRIMARY KEY AUTOINCREMENT,
                    name     TEXT NOT NULL UNIQUE,
                    position INTEGER NOT NULL,
                    archived INTEGER NOT NULL DEFAULT 0
                );
                CREATE TABLE day_habits (
                    date     TEXT NOT NULL REFERENCES days(date) ON DELETE CASCADE,
                    habit_id INTEGER NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
                    PRIMARY KEY (date, habit_id)
                );
                """)
        }
        migrator.registerMigration("v6-sync") { db in
            try db.execute(sql: """
                CREATE TABLE cloud_records (
                    name   TEXT PRIMARY KEY NOT NULL,
                    system BLOB NOT NULL
                );
                CREATE TABLE settings (
                    key   TEXT PRIMARY KEY NOT NULL,
                    value BLOB
                );
                """)
        }
        migrator.registerMigration("v7-voice") { db in
            try db.execute(sql: """
                CREATE TABLE voice_notes (
                    id       TEXT PRIMARY KEY NOT NULL,
                    date     TEXT NOT NULL,
                    created  REAL NOT NULL,
                    modified REAL NOT NULL,
                    title    TEXT NOT NULL DEFAULT '',
                    body     TEXT NOT NULL DEFAULT '',
                    duration REAL,
                    audio    TEXT,
                    state    INTEGER NOT NULL DEFAULT 0,
                    status   TEXT NOT NULL DEFAULT '',
                    device   INTEGER NOT NULL DEFAULT 0,
                    -- 1 when this device's recorder or microphone made the note; 0 when it arrived from iCloud.
                    local    INTEGER NOT NULL DEFAULT 0
                );
                CREATE INDEX voice_notes_by_date ON voice_notes(date, created);
                """)
        }
        return migrator
    }

    static let defaultActivities: [(name: String, icon: String)] = [
        ("Reading", "book"),
        ("Stayed in", "house"),
        ("Friends", "person.2"),
        ("Family", "heart"),
        ("Work", "briefcase"),
        ("Exercise", "dumbbell"),
        ("Cooking", "frying.pan"),
        ("Writing", "pencil"),
        ("Outdoors", "leaf"),
        ("Music", "music.note"),
        ("Travel", "airplane"),
        ("Slept well", "moon"),
    ]
}
