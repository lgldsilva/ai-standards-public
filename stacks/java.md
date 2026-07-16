# Stack: Java / Spring Boot

Applies the core ([../core/](~/.config/ai-standards/core)) with concrete tools. Examples with Maven (Gradle is analogous).

## Tools
| Standard | Tool |
|---|---|
| Unit/integration test | JUnit 5 + AssertJ + Mockito |
| Real infrastructure integration | Testcontainers |
| Coverage | **JaCoCo** |
| Mutation | **PIT (PITest)** |
| Property-based | **jqwik** |
| Static analysis | **SpotBugs** + **Sonar** (sonar-scanner / `sonar-maven-plugin`) |
| Lint/format | Checkstyle / Spotless |

## Commands
```bash
mvn clean verify                      # compile + tests + JaCoCo (coverage gate)
mvn test -Dtest=MyClassTest       # specific test
mvn org.pitest:pitest-maven:mutationCoverage   # mutation (PIT)
mvn verify sonar:sonar                 # Sonar (uses SONAR_HOST_URL/SONAR_TOKEN)
mvn org.owasp:dependency-check-maven:check     # OWASP dependency-check
```

## Coverage gate in pom (JaCoCo ≥ 90%)
```xml
<plugin>
  <groupId>org.jacoco</groupId>
  <artifactId>jacoco-maven-plugin</artifactId>
  <executions>
    <execution><goals><goal>prepare-agent</goal></goals></execution>
    <execution>
      <id>check</id><goals><goal>check</goal></goals>
      <configuration><rules><rule>
        <element>BUNDLE</element>
        <limits>
          <limit><counter>LINE</counter><value>COVEREDRATIO</value><minimum>0.90</minimum></limit>
          <limit><counter>BRANCH</counter><value>COVEREDRATIO</value><minimum>0.90</minimum></limit>
        </limits>
      </rule></rules></configuration>
    </execution>
  </executions>
</plugin>
```

## Property-based (jqwik)
```java
@Property
void balanceNeverNegativeAfterValidDebit(@ForAll @Positive long inicial,
                                            @ForAll @Positive long debito) {
    Assume.that(debito <= inicial);
    var account = new Account(inicial);
    account.debitar(debito);
    assertThat(account.saldo()).isGreaterThanOrEqualTo(0);
}
```

## Design
- Constructor dependency injection (not `@Autowired` on fields) — favors DIP and testability.
- Layers: `domain` (pure) ↔ `application` ↔ `infrastructure` (Spring/JPA adapters).
