/// Conditions générales d'utilisation et mentions légales d'Orbit IPTV.
///
/// Le texte français fait foi (droit français). Les autres langues affichent
/// la version anglaise, fournie à titre de traduction de courtoisie.
library;

typedef LegalArticle = ({String title, List<String> paragraphs});

const String kLegalTermsVersion = '2.0';

List<LegalArticle> legalTermsFor(String languageCode) =>
    languageCode == 'fr' ? _termsFr : _termsEn;

String legalTermsHeading(String languageCode) => languageCode == 'fr'
    ? 'Conditions générales d’utilisation et mentions légales '
        '(version $kLegalTermsVersion)'
    : 'Terms of use and legal notice (version $kLegalTermsVersion)';

const List<LegalArticle> _termsFr = [
  (
    title: 'Article 1 – Objet et acceptation',
    paragraphs: [
      'Les présentes conditions générales d’utilisation (« CGU ») régissent '
          'l’accès et l’usage de l’application Orbit IPTV (anciennement Orbit '
          '3D), de ses mises à jour, modules, services associés et dérivés '
          '(ci-après « l’Application »).',
      'L’installation ou l’utilisation de l’Application emporte acceptation '
          'pleine et entière des CGU. Si vous les refusez, vous devez cesser '
          'immédiatement d’utiliser l’Application et la désinstaller.',
    ],
  ),
  (
    title: 'Article 2 – Éditeur et contact',
    paragraphs: [
      'L’Application est éditée à titre individuel par son auteur, '
          'responsable de publication. Toute demande (droits, signalement, '
          'données personnelles, retrait de contenu) peut être adressée via la '
          'rubrique « Contact » de l’Application ou par le dépôt public du '
          'projet. L’Application est distribuée sous forme de fichier APK '
          'publié sur GitHub ; GitHub, Inc. agit comme simple hébergeur de ce '
          'fichier.',
    ],
  ),
  (
    title: 'Article 3 – Nature du service : lecteur, sans contenu',
    paragraphs: [
      'L’Application est exclusivement un lecteur multimédia (IPTV : M3U, '
          'Xtream Codes, HLS, DASH, etc.). Elle ne fournit, n’héberge, ne '
          'stocke, ne retransmet, ne vend ni ne met à disposition aucune '
          'chaîne, aucun film, aucune série, aucun flux audio ou vidéo, aucun '
          'abonnement et aucune liste de lecture.',
      'Les flux sont fournis par des services tiers choisis et payés par '
          'l’utilisateur (« le Fournisseur »). L’éditeur n’est partie à aucun '
          'contrat entre l’utilisateur et le Fournisseur, n’a aucun lien '
          'avec lui et n’exerce aucun contrôle éditorial, technique ou '
          'juridique sur les contenus qu’il diffuse.',
      'L’Application n’est fournie avec aucun abonnement. Toute mention d’un '
          'fournisseur ou d’une chaîne dans l’Application ou dans sa '
          'documentation est purement illustrative et ne constitue ni '
          'recommandation ni partenariat.',
    ],
  ),
  (
    title: 'Article 4 – Conditions d’utilisation et usages interdits',
    paragraphs: [
      'L’utilisateur déclare avoir la capacité juridique pour s’engager (les '
          'mineurs utilisent l’Application sous la responsabilité de leur '
          'représentant légal) et disposer, pour chaque contenu consulté, de '
          'tous les droits et autorisations nécessaires dans son pays.',
      'Il est strictement interdit : (a) d’utiliser l’Application pour '
          'accéder à des contenus piratés, contrefaits ou diffusés sans '
          'l’autorisation des titulaires de droits ; (b) de contourner des '
          'mesures techniques de protection (DRM, chiffrement, restrictions '
          'géographiques, limitations de connexions simultanées) ; (c) de '
          'partager, revendre ou sous-louer un abonnement en violation de ses '
          'conditions ; (d) d’enregistrer, copier ou redistribuer des '
          'contenus protégés, au-delà de l’exception de copie privée '
          'lorsqu’elle s’applique ; (e) de porter atteinte au '
          'fonctionnement de l’Application ou des services tiers (attaque, '
          'extraction massive, rétro-ingénierie non autorisée par la loi) ; '
          '(f) de tout usage illicite ou contraire à l’ordre public et aux '
          'bonnes mœurs.',
      'Le contrôle parental fourni par l’Application est une aide '
          'technique ; il ne garantit pas le filtrage de tous les contenus '
          'inappropriés, la classification relevant du Fournisseur et des '
          'bases de métadonnées tierces. Les parents restent responsables de '
          'l’usage fait par leurs enfants.',
    ],
  ),
  (
    title: 'Article 5 – Propriété intellectuelle de l’Application',
    paragraphs: [
      'Le code, l’interface, la charte graphique, les logos, les textes, les '
          'icônes originales et l’ensemble des éléments propres à '
          'l’Application sont protégés par le droit d’auteur et demeurent la '
          'propriété de l’éditeur, sous réserve des composants tiers cités à '
          'l’article 6.',
      'L’utilisateur bénéficie d’une licence personnelle, non exclusive, '
          'non cessible, non transférable et révocable d’usage de '
          'l’Application, pour ses besoins privés. Toute reproduction, '
          'modification, redistribution, publication, décompilation ou '
          'création d’œuvre dérivée sans autorisation écrite est interdite, '
          'dans les limites permises par la loi et par les licences '
          'applicables aux composants libres.',
    ],
  ),
  (
    title: 'Article 6 – Services et composants tiers, marques et droits d’auteur',
    paragraphs: [
      'L’Application s’appuie sur des services et bibliothèques tiers, dont '
          'les marques, logos, données et contenus restent la propriété '
          'exclusive de leurs titulaires. Leur mention n’implique aucun '
          'partenariat, parrainage ni approbation :',
      '• TMDb (The Movie Database) : affiches, synopsis, distributions et '
          'notes sont issus de l’API TMDb. « Ce produit utilise l’API TMDb '
          'mais n’est ni approuvé ni certifié par TMDb. » Les données TMDb '
          'ne sont utilisées que dans le cadre de leurs conditions d’API '
          '(usage non commercial, attribution), et chaque image reste la '
          'propriété de son ayant droit (studio, distributeur, artiste).',
      '• TVmaze et OMDb : métadonnées et visuels complémentaires, soumis à '
          'leurs licences et conditions respectives.',
      '• Google : Google Traduction (traduction automatique des synopsis, '
          'sans garantie d’exactitude), Google Sign-In et Google Cast. '
          'Google, Chromecast et Google Cast sont des marques de Google LLC.',
      '• Firebase (Google) : authentification, synchronisation cloud, '
          'vérification d’intégrité de l’application et, selon la version et '
          'les réglages, rapports de plantage et mesures techniques '
          'd’usage.',
      '• YouTube : lecture des bandes-annonces via les services de YouTube, '
          'soumise à ses conditions d’utilisation ; les vidéos restent la '
          'propriété de leurs titulaires.',
      '• Avatars et visuels de profil : fournis par des bibliothèques ou '
          'services tiers (par exemple DiceBear) selon leurs licences.',
      '• Widevine (Google) : technologie de protection de contenus utilisée '
          'pour lire des flux légitimement chiffrés ; elle ne doit jamais '
          'être détournée.',
      '• Bibliothèques open source (Flutter, ExoPlayer/Media3, etc.) : '
          'utilisées conformément à leurs licences respectives, dont les '
          'mentions sont disponibles dans les licences logicielles de '
          'l’Application (réglages / à propos).',
      'Les affiches, jaquettes, logos de chaînes et extraits affichés sont '
          'la propriété de leurs titulaires. Ils ne sont affichés que pour '
          'identifier les œuvres et chaînes ; l’éditeur ne revendique aucun '
          'droit sur eux. Les logos et noms de chaînes fournis par le '
          'Fournisseur proviennent de sa propre liste, sous sa seule '
          'responsabilité.',
    ],
  ),
  (
    title: 'Article 7 – Droits d’auteur, signalement et retrait',
    paragraphs: [
      'L’éditeur respecte les droits de propriété intellectuelle. '
          'L’Application ne stockant aucun contenu protégé, un titulaire de '
          'droits qui estime qu’un élément propre à l’Application (texte, '
          'visuel, code) porte atteinte à ses droits peut le signaler via '
          'la rubrique « Contact », en indiquant son identité, l’œuvre '
          'concernée, la localisation précise du contenu litigieux et la '
          'justification de ses droits.',
      'Pour tout contenu diffusé par un flux, la demande de retrait doit '
          'être adressée au Fournisseur ou à l’hébergeur du flux, seuls en '
          'mesure d’agir sur ce contenu. Toute notification abusive '
          'engage la responsabilité de son auteur.',
    ],
  ),
  (
    title: 'Article 8 – Responsabilité de l’utilisateur',
    paragraphs: [
      'L’utilisateur est seul responsable de l’usage qu’il fait de '
          'l’Application, de la licéité des listes et abonnements qu’il y '
          'configure, des contenus qu’il consulte et des conséquences de '
          'ses actes (sanctions civiles, pénales ou administratives '
          'incluses). Il garantit l’éditeur contre toute réclamation de '
          'tiers résultant d’un usage contraire aux CGU ou à la loi.',
      'L’utilisateur protège ses identifiants d’abonnement et de compte ; '
          'toute activité réalisée avec ses accès est présumée de son fait.',
    ],
  ),
  (
    title: 'Article 9 – Garanties et limitation de responsabilité',
    paragraphs: [
      'L’Application est fournie « en l’état » et « selon disponibilité », '
          'sans garantie d’aucune sorte, expresse ou implicite, notamment '
          'd’absence d’erreur, de continuité, de compatibilité avec un '
          'appareil, de qualité de lecture ou d’adéquation à un usage '
          'particulier. Les mises à jour peuvent modifier ou retirer des '
          'fonctionnalités.',
      'Dans les limites autorisées par la loi, l’éditeur n’est responsable '
          'ni de la disponibilité, de la légalité, de la qualité ou de '
          'l’exactitude des flux, guides de programmes (EPG), métadonnées '
          'et traductions provenant de tiers ; ni des interruptions, '
          'pertes de données, dommages indirects ou immatériels ; ni des '
          'litiges entre l’utilisateur et son Fournisseur ou un service '
          'tiers. Rien dans les CGU n’exclut une responsabilité qui ne peut '
          'l’être légalement (dol, faute lourde, dommages corporels) ni les '
          'droits impératifs du consommateur.',
    ],
  ),
  (
    title: 'Article 10 – Données personnelles et confidentialité',
    paragraphs: [
      'Les profils, favoris, historique, progression de lecture, réglages '
          'et abonnements sont stockés localement sur l’appareil. Les '
          'identifiants d’abonnement sont conservés dans le stockage '
          'sécurisé de l’appareil et ne sont transmis qu’au serveur du '
          'Fournisseur que vous avez configuré.',
      'Si vous activez la synchronisation cloud ou la connexion Google, '
          'les données choisies sont transmises à l’infrastructure Firebase '
          '(Google) de l’Application, de façon chiffrée lorsque '
          'l’Application l’indique, afin de les restaurer sur vos appareils. '
          'Le traitement repose sur votre consentement et sur la nécessité '
          'de fournir la fonction demandée ; vous pouvez le retirer en '
          'désactivant la synchronisation et en supprimant votre compte ou '
          'vos profils.',
      'Pour afficher les métadonnées, l’Application envoie à TMDb, TVmaze, '
          'OMDb, Google Traduction et aux services d’images des requêtes '
          'contenant notamment des titres d’œuvres et l’adresse IP '
          'inhérente à toute connexion ; ces services appliquent leurs '
          'propres politiques de confidentialité. Les requêtes vers votre '
          'Fournisseur sont soumises à sa propre politique.',
      'Conformément au RGPD et à la loi Informatique et Libertés, vous '
          'disposez des droits d’accès, de rectification, d’effacement, '
          'd’opposition, de limitation et de portabilité, exerçables via la '
          'rubrique « Contact ». Vous pouvez introduire une réclamation '
          'auprès de la CNIL (cnil.fr). L’Application n’est pas destinée à '
          'collecter sciemment des données d’enfants de moins de 15 ans '
          'sans autorisation parentale. Aucune donnée n’est vendue.',
    ],
  ),
  (
    title: 'Article 11 – Disponibilité, mises à jour et fin d’accès',
    paragraphs: [
      'L’éditeur peut faire évoluer, suspendre ou arrêter tout ou partie '
          'de l’Application à tout moment, notamment en cas de risque '
          'juridique, de demande d’un tiers titulaire de droits ou '
          'd’évolution d’un service tiers. L’utilisateur peut cesser '
          'l’usage et désinstaller l’Application à tout moment. En cas de '
          'manquement aux CGU, l’éditeur peut restreindre l’accès aux '
          'services associés (cloud, comptes) sans préavis.',
    ],
  ),
  (
    title: 'Article 12 – Modification des CGU',
    paragraphs: [
      'Les CGU peuvent être modifiées pour tenir compte des évolutions '
          'légales, techniques ou fonctionnelles. La version applicable est '
          'celle affichée dans l’Application ; la poursuite de l’usage '
          'après mise à jour vaut acceptation. Une nouvelle acceptation '
          'peut être demandée pour une modification substantielle.',
    ],
  ),
  (
    title: 'Article 13 – Stipulations générales, droit applicable',
    paragraphs: [
      'Si une stipulation des CGU est déclarée nulle ou inapplicable, les '
          'autres demeurent en vigueur. Le fait de ne pas se prévaloir '
          'd’un manquement n’emporte pas renonciation. Les CGU forment '
          'l’intégralité de l’accord entre les parties pour l’Application.',
      'Les CGU sont régies par le droit français. En cas de litige, une '
          'solution amiable sera recherchée en priorité. Le consommateur '
          'peut recourir gratuitement à un médiateur de la consommation et '
          'à la plateforme européenne de règlement en ligne des litiges ; à '
          'défaut, les tribunaux français compétents seront saisis, sans '
          'préjudice des règles impératives de compétence applicables au '
          'consommateur de son pays de résidence.',
      'Ce document est une information générale ; il ne remplace pas un '
          'conseil juridique personnalisé.',
    ],
  ),
];

const List<LegalArticle> _termsEn = [
  (
    title: 'Article 1 – Purpose and acceptance',
    paragraphs: [
      'These terms of use (“Terms”) govern access to and use of the Orbit '
          'IPTV application (formerly Orbit 3D), its updates, modules, '
          'related services and derivatives (the “App”).',
      'Installing or using the App means you fully accept the Terms. If you '
          'do not accept them, stop using the App and uninstall it. The '
          'French version prevails in case of discrepancy.',
    ],
  ),
  (
    title: 'Article 2 – Publisher and contact',
    paragraphs: [
      'The App is published by an individual author, who is the publication '
          'manager. Requests (rights, reports, personal data, content '
          'removal) can be sent through the “Contact” section of the App or '
          'the project’s public repository. The App is distributed as an APK '
          'file on GitHub; GitHub, Inc. acts only as host of that file.',
    ],
  ),
  (
    title: 'Article 3 – Nature of the service: a player, no content',
    paragraphs: [
      'The App is solely a media player (IPTV: M3U, Xtream Codes, HLS, DASH, '
          'etc.). It does not provide, host, store, retransmit or sell any '
          'channel, film, series, audio or video stream, subscription or '
          'playlist.',
      'Streams are supplied by third-party services chosen and paid for by '
          'the user (the “Provider”). The publisher is not party to any '
          'contract between the user and the Provider, has no affiliation '
          'with it, and exercises no editorial, technical or legal control '
          'over the content it delivers.',
      'No subscription is bundled with the App. Any mention of a provider or '
          'channel is illustrative only and is neither a recommendation nor '
          'a partnership.',
    ],
  ),
  (
    title: 'Article 4 – Conditions of use and prohibited uses',
    paragraphs: [
      'You represent that you have legal capacity (minors use the App under '
          'the responsibility of their legal guardian) and that you hold all '
          'rights and authorisations required in your country for each item '
          'you watch.',
      'The following is strictly prohibited: (a) using the App to access '
          'pirated, counterfeit or unauthorised content; (b) circumventing '
          'technical protection measures (DRM, encryption, geo-restrictions, '
          'concurrent-connection limits); (c) sharing, reselling or '
          'sub-letting a subscription in breach of its terms; (d) recording, '
          'copying or redistributing protected content beyond any private '
          'copy exception that may apply; (e) disrupting the App or '
          'third-party services (attacks, mass scraping, reverse '
          'engineering not permitted by law); (f) any unlawful use.',
      'Parental controls are a technical aid and do not guarantee that all '
          'inappropriate content is filtered; classification depends on the '
          'Provider and third-party metadata. Parents remain responsible for '
          'their children’s use.',
    ],
  ),
  (
    title: 'Article 5 – Intellectual property in the App',
    paragraphs: [
      'The code, interface, graphic identity, logos, texts, original icons '
          'and all elements specific to the App are protected by copyright '
          'and remain the publisher’s property, subject to the third-party '
          'components in Article 6.',
      'You receive a personal, non-exclusive, non-transferable, revocable '
          'licence to use the App for private purposes. Any reproduction, '
          'modification, redistribution, publication, decompilation or '
          'derivative work without written permission is prohibited, within '
          'the limits of the law and the licences of open-source components.',
    ],
  ),
  (
    title: 'Article 6 – Third-party services, trademarks and copyright',
    paragraphs: [
      'The App relies on third-party services and libraries whose '
          'trademarks, logos, data and content remain the exclusive property '
          'of their owners. Naming them implies no partnership, sponsorship '
          'or endorsement:',
      '• TMDb (The Movie Database): posters, synopses, casts and ratings '
          'come from the TMDb API. “This product uses the TMDb API but is '
          'not endorsed or certified by TMDb.” TMDb data is used only under '
          'its API terms (non-commercial use, attribution); each image '
          'remains the property of its rights holder.',
      '• TVmaze and OMDb: complementary metadata and visuals, subject to '
          'their own licences and terms.',
      '• Google: Google Translate (machine translation of synopses, without '
          'any guarantee of accuracy), Google Sign-In and Google Cast. '
          'Google, Chromecast and Google Cast are trademarks of Google LLC.',
      '• Firebase (Google): authentication, cloud sync, app integrity '
          'checks and, depending on version and settings, crash reports and '
          'technical usage measurements.',
      '• YouTube: trailer playback through YouTube services, subject to its '
          'terms; videos remain the property of their owners.',
      '• Avatars and profile visuals: supplied by third-party libraries or '
          'services (for example DiceBear) under their licences.',
      '• Widevine (Google): content-protection technology used to play '
          'legitimately encrypted streams; it must never be misused.',
      '• Open-source libraries (Flutter, ExoPlayer/Media3, etc.): used '
          'under their respective licences, available in the App’s software '
          'licences page.',
      'Posters, covers, channel logos and extracts displayed belong to their '
          'owners and are shown only to identify works and channels; the '
          'publisher claims no right in them. Channel names and logos '
          'supplied by the Provider come from its own list, under its sole '
          'responsibility.',
    ],
  ),
  (
    title: 'Article 7 – Copyright, notices and takedown',
    paragraphs: [
      'The publisher respects intellectual property. Since the App stores '
          'no protected content, a rights holder who believes an element '
          'specific to the App (text, visual, code) infringes their rights '
          'may notify the publisher via “Contact”, stating identity, the '
          'work concerned, the exact location of the disputed item and proof '
          'of rights.',
      'For content delivered by a stream, takedown requests must be sent to '
          'the Provider or stream host, who alone can act on that content. '
          'Abusive notices engage the sender’s liability.',
    ],
  ),
  (
    title: 'Article 8 – User responsibility',
    paragraphs: [
      'You are solely responsible for your use of the App, for the '
          'lawfulness of the lists and subscriptions you configure, for the '
          'content you watch and for the consequences (including civil, '
          'criminal or administrative penalties). You indemnify the '
          'publisher against any third-party claim arising from use '
          'contrary to the Terms or the law.',
      'You must protect your subscription and account credentials; activity '
          'carried out with them is presumed to be yours.',
    ],
  ),
  (
    title: 'Article 9 – Warranties and limitation of liability',
    paragraphs: [
      'The App is provided “as is” and “as available”, without warranty of '
          'any kind, express or implied, including freedom from errors, '
          'continuity, device compatibility, playback quality or fitness for '
          'a particular purpose. Updates may change or remove features.',
      'To the extent permitted by law, the publisher is not liable for the '
          'availability, legality, quality or accuracy of streams, programme '
          'guides (EPG), metadata and translations supplied by third '
          'parties; for interruptions, data loss, indirect or intangible '
          'damage; or for disputes between you and your Provider or a '
          'third-party service. Nothing in the Terms excludes liability that '
          'cannot lawfully be excluded (wilful misconduct, gross negligence, '
          'personal injury) or mandatory consumer rights.',
    ],
  ),
  (
    title: 'Article 10 – Personal data and privacy',
    paragraphs: [
      'Profiles, favourites, history, playback progress, settings and '
          'subscriptions are stored locally on the device. Subscription '
          'credentials are kept in the device’s secure storage and sent '
          'only to the Provider server you configured.',
      'If you enable cloud sync or Google sign-in, the data you select is '
          'sent to the App’s Firebase (Google) infrastructure, encrypted '
          'where the App states so, to restore it on your devices. '
          'Processing relies on your consent and on the need to provide the '
          'requested feature; you can withdraw it by disabling sync and '
          'deleting your account or profiles.',
      'To display metadata, the App sends requests to TMDb, TVmaze, OMDb, '
          'Google Translate and image services, containing in particular '
          'work titles and the IP address inherent to any connection; these '
          'services apply their own privacy policies. Requests to your '
          'Provider are subject to its own policy.',
      'Under the GDPR you have rights of access, rectification, erasure, '
          'objection, restriction and portability, exercisable via '
          '“Contact”, and the right to complain to your data protection '
          'authority (in France, the CNIL). The App is not intended to '
          'knowingly collect data from children under 15 without parental '
          'authorisation. No data is sold.',
    ],
  ),
  (
    title: 'Article 11 – Availability, updates and termination',
    paragraphs: [
      'The publisher may change, suspend or discontinue all or part of the '
          'App at any time, notably in case of legal risk, a rights-holder '
          'request or a change in a third-party service. You may stop using '
          'and uninstall the App at any time. In case of breach, the '
          'publisher may restrict access to associated services (cloud, '
          'accounts) without notice.',
    ],
  ),
  (
    title: 'Article 12 – Changes to the Terms',
    paragraphs: [
      'The Terms may be amended to reflect legal, technical or functional '
          'changes. The applicable version is the one shown in the App; '
          'continued use after an update means acceptance. Re-acceptance '
          'may be requested for a substantial change.',
    ],
  ),
  (
    title: 'Article 13 – General provisions and governing law',
    paragraphs: [
      'If any provision is held invalid or unenforceable, the others '
          'remain in force. Failure to enforce a breach is not a waiver. '
          'The Terms are the entire agreement regarding the App.',
      'The Terms are governed by French law. An amicable solution will be '
          'sought first. Consumers may use a consumer mediator free of '
          'charge and the EU online dispute resolution platform; otherwise '
          'the competent French courts apply, without prejudice to '
          'mandatory consumer jurisdiction rules in your country of '
          'residence.',
      'This document is general information and is not a substitute for '
          'personalised legal advice.',
    ],
  ),
];
