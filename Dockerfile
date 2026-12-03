# ---------- Étape 1 : build ----------
FROM eclipse-temurin:26-jdk AS build
WORKDIR /workspace

# Copier d'abord les fichiers Maven pour profiter du cache Docker des dépendances
COPY mvnw pom.xml ./
COPY .mvn .mvn
RUN chmod +x mvnw && ./mvnw -B -q dependency:go-offline

COPY src src
RUN ./mvnw -B -q clean package -DskipTests

# ---------- Étape 2 : runtime ----------
FROM eclipse-temurin:26-jre
WORKDIR /app

# Utilisateur non-root
RUN groupadd --system app && useradd --system --gid app --no-create-home app

COPY --from=build /workspace/target/*.jar app.jar

USER app
EXPOSE 8080

# La JVM dimensionne le heap d'après la mémoire du conteneur
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"

# Aucun secret ni profil dans l'image : tout est fourni à l'exécution
# (SPRING_PROFILES_ACTIVE, NEON_*, ENTRA_*) via `docker run -e` ou les variables de Container Apps.
ENTRYPOINT ["java", "-jar", "/app/app.jar"]