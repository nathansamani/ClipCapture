# ClipCapture

Petit utilitaire macOS pour capturer une zone ou l’écran principal et copier une image compressée, en utilisant le sélecteur système. Il n’observe pas le presse-papier et ne modifie pas les images déjà copiées.

Avec l’autorisation Accessibilité, ⌘⇧3 et ⌘⇧4 (avec ou sans Contrôle) lancent une capture. ⌘⇧5 reste le panneau macOS. Le menu de l’icône dans la barre des menus permet de capturer, activer les raccourcis, gérer l’ouverture à la connexion et quitter. Si l’application est arrêtée, les raccourcis macOS retrouvent leur comportement normal.

La capture est créée dans un dossier temporaire privé puis supprimée après traitement. Pour une image opaque, l’application conserve le plus petit résultat entre le PNG d’origine, un JPEG qualité 60 % et, si pngquant est déjà installé via Homebrew, un PNG optimisé (qualité 60–80). Le PNG optimisé réduit le nombre de couleurs : il peut donc comporter de légères différences. Une image contenant de la transparence reste en PNG d’origine. Si le presse-papier change pendant la capture, le nouveau contenu est préservé. Les copies d’images depuis d’autres applications ne sont pas traitées.

Construire : `./build.sh`. L’application générée se trouve dans `build/ClipCapture.app` ; elle utilise par défaut une signature locale ad hoc. Pour conserver une identité stable entre les mises à jour, définir `CLIPCAPTURE_SIGN_IDENTITY` avec une identité de signature valide avant de lancer le script. Une autorisation macOS peut être demandée lors du changement de signature. Ne pas remplacer une application en cours d’exécution.
