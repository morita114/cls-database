# データベース演習資料

## 環境構築
### Ubuntu 24.04.4 LTS on Windows Subsystem for Linux 用のセットアップ手順
`lemp_setup_wsl.sh`をroot権限で実行してください．
```shell
$ sudo bash lemp_setup_wsl.sh
```

正常修了できた場合は， 各サービスへアクセス出来るかを確認してください．


### MacOSでのセットアップ手順
Homebrewが使える環境で一般ユーザ権限で実行してください．
```shell
$ bash lemp_setup_mac.sh
```

正常修了できた場合は， 各サービスへアクセス出来るかを確認してください．



---
## 仮想環境の起動
### WSL環境
WSLをシャットダウンするまでは起動したままになるので，演習時に一度実行してください．
```shell
$ sudo bash lemp_start.sh
```

### MacOS環境
```shell
$ bash lemp_start.sh
```


---
## 各サービスへのアクセス方法
### Webページ
- ブラウザで `http://localhost` 以下のURLヘアクセスしてください．
  - MacOSの場合は，ポート番号指定を追加した `http://localhost:8080/` ヘアクセスしてください．
- ファイル名を指定しない場合は，指定したディレクトリ内の _index.php_ → _index.html_ → _index.htm_ の順に試行しアクセスできたものが表示される．
- `http://localhost/` ヘアクセスすると，WSL上の `/var/www/html/` をルートディレクトリとしてアクセス出来る．

### MySQLデータベース
`Enter password`の後に`lemp_setup_*.sh`の`MYSQL_ROOT_PASSWORD`に指定した文字列をパスワードとして入力する．
```shell
$ mysql -u root -p
Enter password: ここにパスワードを入力（入力した文字は表示されませんが，入力はされています）
```
