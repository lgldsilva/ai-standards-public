# Stack: Java / Spring Boot

Aplica o núcleo ([../core/](~/.config/ai-standards/core)) com ferramentas concretas. Exemplos com Maven (Gradle análogo).

## Ferramentas
| Padrão | Ferramenta |
|---|---|
| Teste unitário/integração | JUnit 5 + AssertJ + Mockito |
| Integração com infra real | Testcontainers |
| Cobertura | **JaCoCo** |
| Mutação | **PIT (PITest)** |
| Property-based | **jqwik** |
| Análise estática | **SpotBugs** + **Sonar** (sonar-scanner / `sonar-maven-plugin`) |
| Lint/format | Checkstyle / Spotless |

## Comandos
```bash
mvn clean verify                      # compila + testes + JaCoCo (gate de cobertura)
mvn test -Dtest=MinhaClasseTest       # teste específico
mvn org.pitest:pitest-maven:mutationCoverage   # mutação (PIT)
mvn verify sonar:sonar                 # Sonar (usa SONAR_HOST_URL/SONAR_TOKEN)
mvn org.owasp:dependency-check-maven:check     # OWASP dependency-check
```

## Gate de cobertura no pom (JaCoCo ≥ 90%)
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
void saldoNuncaFicaNegativoAposDebitoValido(@ForAll @Positive long inicial,
                                            @ForAll @Positive long debito) {
    Assume.that(debito <= inicial);
    var conta = new Conta(inicial);
    conta.debitar(debito);
    assertThat(conta.saldo()).isGreaterThanOrEqualTo(0);
}
```

## Design
- Injeção de dependência via construtor (não `@Autowired` em campo) — favorece DIP e testabilidade.
- Camadas: `domain` (puro) ↔ `application` ↔ `infrastructure` (adapters Spring/JPA).
