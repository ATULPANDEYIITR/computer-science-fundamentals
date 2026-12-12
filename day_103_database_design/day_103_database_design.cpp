#include <algorithm>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace std;

/*
 * Database Design: University Course Registration System
 * C++17 implementation.
 *
 * Defines entities, primary keys, relationships, cardinalities,
 * validates the schema, and generates a Mermaid ER diagram.
 */

struct Entity {
    string name;
    vector<string> attributes;
    string primaryKey;
};

struct Relationship {
    string source;
    string target;
    string cardinality;
    string description;
};

class DatabaseDesigner {
private:
    vector<Entity> entities;
    vector<Relationship> relationships;

    static bool validIdentifier(const string& value) {
        if (value.empty()) {
            return false;
        }

        auto validStart = [](char c) {
            return (c >= 'A' && c <= 'Z') ||
                   (c >= 'a' && c <= 'z') ||
                   c == '_';
        };

        auto validCharacter = [&](char c) {
            return validStart(c) || (c >= '0' && c <= '9');
        };

        if (!validStart(value.front())) {
            return false;
        }

        return all_of(value.begin(), value.end(), validCharacter);
    }

public:
    DatabaseDesigner() {
        entities = {
            {"Department",
             {"department_id", "department_name", "location"},
             "department_id"},

            {"Student",
             {"student_id", "first_name", "last_name",
              "email", "department_id"},
             "student_id"},

            {"Instructor",
             {"instructor_id", "instructor_name",
              "email", "department_id"},
             "instructor_id"},

            {"Course",
             {"course_id", "course_name", "credits",
              "department_id"},
             "course_id"},

            {"CourseSection",
             {"section_id", "course_id", "instructor_id",
              "semester", "academic_year", "capacity"},
             "section_id"},

            {"Enrollment",
             {"enrollment_id", "student_id", "section_id",
              "enrollment_date", "grade"},
             "enrollment_id"}
        };

        relationships = {
            {"Department", "Student", "1:N",
             "One department has many students."},

            {"Department", "Instructor", "1:N",
             "One department employs many instructors."},

            {"Department", "Course", "1:N",
             "One department offers many courses."},

            {"Course", "CourseSection", "1:N",
             "One course can have multiple sections."},

            {"Instructor", "CourseSection", "1:N",
             "One instructor can teach multiple sections."},

            {"Student", "Enrollment", "1:N",
             "One student can have multiple enrollments."},

            {"CourseSection", "Enrollment", "1:N",
             "One section can have multiple enrollments."}
        };
    }

    void validate() const {
        unordered_map<string, const Entity*> entityMap;

        for (const auto& entity : entities) {
            if (!validIdentifier(entity.name)) {
                throw runtime_error("Invalid entity name: " + entity.name);
            }

            if (entityMap.count(entity.name)) {
                throw runtime_error("Duplicate entity: " + entity.name);
            }

            if (entity.attributes.empty()) {
                throw runtime_error(entity.name + " has no attributes.");
            }

            unordered_set<string> attributes;

            for (const auto& attribute : entity.attributes) {
                if (!validIdentifier(attribute)) {
                    throw runtime_error("Invalid attribute: " + attribute);
                }

                if (!attributes.insert(attribute).second) {
                    throw runtime_error(
                        "Duplicate attribute in " + entity.name
                    );
                }
            }

            if (!attributes.count(entity.primaryKey)) {
                throw runtime_error(
                    "Primary key missing in " + entity.name
                );
            }

            entityMap.emplace(entity.name, &entity);
        }

        const set<string> validCardinalities = {
            "1:1", "1:N", "N:M"
        };

        for (const auto& relationship : relationships) {
            if (!entityMap.count(relationship.source)) {
                throw runtime_error(
                    "Unknown source entity: " + relationship.source
                );
            }

            if (!entityMap.count(relationship.target)) {
                throw runtime_error(
                    "Unknown target entity: " + relationship.target
                );
            }

            if (!validCardinalities.count(relationship.cardinality)) {
                throw runtime_error("Invalid relationship cardinality.");
            }
        }
    }

    string generateERD() const {
        string result = "erDiagram\n";

        for (const auto& relationship : relationships) {
            result += "    " + relationship.source +
                      " ||--o{ " + relationship.target +
                      " : \"" + relationship.description + "\"\n";
        }

        for (const auto& entity : entities) {
            result += "    " + entity.name + " {\n";

            for (const auto& attribute : entity.attributes) {
                string marker =
                    attribute == entity.primaryKey ? " PK" : "";

                result += "        string " + attribute +
                          marker + "\n";
            }

            result += "    }\n";
        }

        return result;
    }

    void generateReport() const {
        cout << "UNIVERSITY DATABASE SCHEMA\n";
        cout << string(55, '=') << "\n";

        for (const auto& entity : entities) {
            cout << "\nENTITY: " << entity.name << "\n";
            cout << "PRIMARY KEY: " << entity.primaryKey << "\n";
            cout << "ATTRIBUTES:\n";

            for (const auto& attribute : entity.attributes) {
                cout << "  - " << attribute << "\n";
            }
        }

        cout << "\nRELATIONSHIPS\n";
        cout << string(55, '-') << "\n";

        for (const auto& relationship : relationships) {
            cout << relationship.source << " -- "
                 << relationship.cardinality << " --> "
                 << relationship.target << "\n";
        }
    }

    void run() const {
        validate();

        generateReport();

        cout << "\n\nENTITY RELATIONSHIP DIAGRAM\n";
        cout << string(55, '=') << "\n";
        cout << generateERD();

        cout << "\nVALIDATION\n";
        cout << string(55, '=') << "\n";
        cout << "Database design validation successful.\n";
        cout << "Entities: " << entities.size() << "\n";
        cout << "Relationships: " << relationships.size() << "\n";
    }
};

int main() {
    try {
        DatabaseDesigner designer;
        designer.run();
    } catch (const exception& error) {
        cerr << "Database design error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
