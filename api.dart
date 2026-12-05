import 'dart:convert';
import 'dart:io';
import 'package:mysql_dart/mysql_dart.dart';

Future<MySQLConnection> abrirConexao() async {
  final conexao = await MySQLConnection.createConnection(
    host: '127.0.0.1',
    port: 3306,
    userName: 'root',
    password: '',
    databaseName: 'infostock',
    secure: false,
  );

  await conexao.connect();
  return conexao;
}

Future<void> responder(HttpResponse resposta, int status, Object dados) async {
  resposta.statusCode = status;
  resposta.headers.contentType =
      ContentType('application', 'json', charset: 'utf-8');
  resposta.write(jsonEncode(dados));
  await resposta.close();
}

// ---------------------------------------------------------------------------
// ESTOQUE
// ---------------------------------------------------------------------------

Future<Map<String, String>?> lerEstoque(HttpRequest requisicao) async {
  final texto = await utf8.decoder.bind(requisicao).join();
  final dados = jsonDecode(texto);
  if (dados is! Map ||
      dados['NomeProduto'] is! String ||
      dados['MarcaProduto'] is! String ||
      dados['QuantidadeProduto'] is! int ||
      dados['ValorProduto'] is! double) {
    return null;
  }
  final produto = (dados['NomeProduto'] as String).trim();
  final marca = (dados['MarcaProduto'] as String).trim();
  final quantidade = (dados['QuantidadeProduto'] as int).trim();
  final valor = (dados['ValorProduto'] as double).trim();
  if (marca.isEmpty || placa.isEmpty || quantidade.isEmpty || valor.isEmpty ) return null;
  return {
    'NomeProduto': produto,
    'MarcaProduto': marca,
    'QuantidadeProduto': quantidade,
    'ValorProduto': valor,
  };
}

Future<void> atender(HttpRequest requisicao) async {
  final metodo = requisicao.method;
  // Ignora segmentos vazios (trata /produtos/ igual a /produtos).
  final partes =
      requisicao.uri.pathSegments.where((s) => s.isNotEmpty).toList();
  MySQLConnection? conexao;

  try {
    if (partes.isEmpty || partes.first != 'produto' || partes.length > 2) {
      await responder(
          requisicao.response, 404, {'erro': 'Rota nao encontrada.'});
      return;
    }

    final colecao = partes.length == 1;
    final permitido = (colecao && (metodo == 'GET' || metodo == 'POST')) ||
        (!colecao &&
            (metodo == 'GET' || metodo == 'PUT' || metodo == 'DELETE'));
    if (!permitido) {
      await responder(
          requisicao.response, 405, {'erro': 'Metodo nao permitido.'});
      return;
    }

    int? id;
    if (!colecao) {
      id = int.tryParse(partes[1]);
      if (id == null || id <= 0) {
        await responder(requisicao.response, 400, {'erro': 'ID invalido.'});
        return;
      }
    }

    Map<String, String>? produto;
    if (metodo == 'POST' || metodo == 'PUT') {
      produto = await lerProduto(requisicao);
      if (produto == null) {
        await responder(requisicao.response, 400, {
          'erro': 'Informe NomeProduto, MarcaProduto, QuantidadeProduto e ValorProduto.'
        });
        return;
      }
    }

    conexao = await abrirConexao();

    if (metodo == 'GET') {
      // GET /produto -> lista todos
      if (colecao) {
        final resultadoLista = await conexao.execute(
          'SELECT `idProduto`, `NomeProduto`, `MarcaProduto`, `QuantidadeProduto`, `ValorProduto` '
          'FROM `tabelaproduto`',
        );
        final lista = resultadoLista.rows.map((linha) {
          final d = linha.assoc();
          return {
            'idProduto': int.tryParse(d['idProduto'] ?? '') ?? d['idProduto'],
            'NomeProduto': d['NomeProduto'],
            'MarcaProduto': d['MarcaProduto'],
            'QuantidadeProduto': d['QuantidadeProduto'],
            'ValorProduto': d['ValorProduto'],
          };
        }).toList();
        await responder(requisicao.response, 200, lista);
        return;
      }

      // GET /carros/:id -> busca um
      final resultado = await conexao.execute(
        'SELECT `idProduto`, `NomeProduto`, `MarcaProduto`, `QuantidadeProduto`, `ValorProduto` '
        'FROM `tabelaproduto` WHERE `idProduto` = :id',
        {'id': id},
      );

      if (resultado.rows.isEmpty) {
        await responder(
            requisicao.response, 404, {'erro': 'Produto nao encontrado.'});
        return;
      }

      final dados = resultado.rows.first.assoc();

      await responder(requisicao.response, 200, {
        'idProduto': int.tryParse(dados['idProduto'] ?? '') ?? dados['idProduto'],
        'NomeProduto': dados['NomeProduto'],
        'MarcaProduto': dados['MarcaProduto'],
        'QuantidadeProduto': dados['Quantidadeproduto'],
        'ValorProduto': dados['ValorProduto'],
      });
      return;
    }

    if (metodo == 'POST') {
      await conexao.execute(
        'INSERT INTO `tabelaproduto` '
        '(`NomeProduto`, `MarcaProduto`, `QuantidadeProduto`, `ValorProduto`) '
        'VALUES (:produto, :marca, :quantidade, :valor)',
        {
          'produto': produto!['NomeProduto'],
          'marca': produto['MarcaProduto'],
          'quantidade': produto['QuantidadeProduto'],
          'valor': produto['ValorProduto'],
        },
      );
      final resultadoId =
          await conexao.execute('SELECT LAST_INSERT_ID() AS id');
      final novoId = int.tryParse(resultadoId.rows.first.colByName('id') ?? '');
      await responder(
          requisicao.response, 201, {'idProduto': novoId, ...produto});
      return;
    }

    // Confere se o produto existe antes de alterar ou excluir.
    final existente = await conexao.execute(
      'SELECT `idProduto` FROM `tabelaproduto` WHERE `idProduto` = :id',
      {'id': id},
    );
    if (existente.rows.isEmpty) {
      await responder(
          requisicao.response, 404, {'erro': 'Produto nao encontrado.'});
      return;
    }

    if (metodo == 'PUT') {
      await conexao.execute(
        'UPDATE `tabelaproduto` SET '
        '`NomeProduto` = :produto, `MarcaProduto` = :marca, '
        '`QuantidadeProduto` = :quantidade, `ValorProduto` = :valor WHERE `idProduto` = :id',
        {
          'produto': produto!['NomeProduto'],
          'marca': produto['MarcaProduto'],
          'quantidade': produto['QuantidadeProduto'],
          'valor': produto['ValorProduto'],
          'id': id,
        },
      );
      await responder(requisicao.response, 200, {
        'mensagem': 'Produto atualizado.',
        'idProduto': id,
        ...produto,
      });
      return;
    }

    if (metodo == 'DELETE') {
      await conexao.execute(
        'DELETE FROM `tabelaCadastroCarros` WHERE `idCarro` = :id',
        {'id': id},
      );
      await responder(
          requisicao.response, 200, {'mensagem': 'Carro excluido.'});
      return;
    }
  } on FormatException {
    await responder(requisicao.response, 400, {'erro': 'JSON invalido.'});
  } catch (erro) {
    stderr.writeln('Erro na API: $erro');
    await responder(requisicao.response, 500,
        {'erro': 'Erro interno no servidor ou no banco de dados.'});
  } finally {
    await conexao?.close();
  }
}

// ---------------------------------------------------------------------------
// SERVIDOR
// ---------------------------------------------------------------------------

Future<void> main() async {
  // Inicia o servidor na porta 8080
  final servidor = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    8080,
  );

  print('API OficinaGeral em http://localhost:8080');

  // Aguarda as requisicoes HTTP
  await for (final requisicao in servidor) {
    // Identifica os segmentos da URL (ignorando barras sobrando)
    final partes =
        requisicao.uri.pathSegments.where((s) => s.isNotEmpty).toList();

    // ROTA DE CARROS
    if (partes.isNotEmpty && partes.first == 'carros') {
      await atender(requisicao);
    }
}
}