
COMPOSE = docker compose
BACKUP_DIR := backup

.DEFAULT_GOAL := all

all: up

up:
	$(COMPOSE) up

down:
	$(COMPOSE) down

start:
	$(COMPOSE) start

stop:
	$(COMPOSE) stop

restart:
	$(COMPOSE) restart

logs:
	$(COMPOSE) logs -f

ps:
	$(COMPOSE) ps

backup:
	@set -eu; \
	mkdir -p $(BACKUP_DIR); \
	$(COMPOSE) stop shop; \
	trap '$(COMPOSE) up -d shop' EXIT; \
	$(COMPOSE) up -d db; \
	echo "Creating database backup..."; \
	$(COMPOSE) exec -T db sh -ec \
		'mysqldump -u root -p"$$MYSQL_ROOT_PASSWORD" --single-transaction --no-tablespaces "$$MYSQL_DATABASE" > /tmp/prestashop-backup.sql'; \
	$(COMPOSE) cp db:/tmp/prestashop-backup.sql $(BACKUP_DIR)/prestashop.sql; \
	echo "Creating file backup..."; \
	sudo tar -czpf $(BACKUP_DIR)/prestashop-files.tar.gz -C data prestashop; \
	echo "Validating backups..."; \
	grep -q 'Dump completed' $(BACKUP_DIR)/prestashop.sql; \
	grep -q '^CREATE TABLE' $(BACKUP_DIR)/prestashop.sql; \
	tar -tzf $(BACKUP_DIR)/prestashop-files.tar.gz > /dev/null; \
	tar -tzf $(BACKUP_DIR)/prestashop-files.tar.gz | grep -q 'prestashop/img/p/'; \
	echo "Backup successful."; \
	ls -lh $(BACKUP_DIR)/prestashop.sql $(BACKUP_DIR)/prestashop-files.tar.gz

restore:
	@set -eu; \
	test -s $(BACKUP_DIR)/prestashop.sql; \
	test -s $(BACKUP_DIR)/prestashop-files.tar.gz; \
	grep -q 'Dump completed' $(BACKUP_DIR)/prestashop.sql; \
	tar -tzf $(BACKUP_DIR)/prestashop-files.tar.gz > /dev/null; \
	echo "WARNING: Existing shop and database data will be deleted."; \
	printf "Type RESTORE to continue: "; \
	read confirmation; \
	test "$$confirmation" = "RESTORE" || { echo "Cancelled."; exit 1; }; \
	$(COMPOSE) down; \
	sudo rm -rf data/mysql data/prestashop; \
	mkdir -p data; \
	sudo tar -xzpf $(BACKUP_DIR)/prestashop-files.tar.gz -C data; \
	echo "Starting database..."; \
	$(COMPOSE) up -d db; \
	echo "Waiting for MySQL..."; \
	ready=0; \
	for i in $$(seq 1 60); do \
		if $(COMPOSE) exec -T db sh -c \
			'mysqladmin ping -u root -p"$$MYSQL_ROOT_PASSWORD" --silent' \
			> /dev/null 2>&1; then \
			ready=1; \
			break; \
		fi; \
		sleep 2; \
	done; \
	test "$$ready" -eq 1 || { echo "MySQL startup timeout."; exit 1; }; \
	echo "Importing database..."; \
	$(COMPOSE) cp $(BACKUP_DIR)/prestashop.sql db:/tmp/prestashop-restore.sql; \
	$(COMPOSE) exec -T db sh -ec \
		'mysql -u root -p"$$MYSQL_ROOT_PASSWORD" "$$MYSQL_DATABASE" < /tmp/prestashop-restore.sql'; \
	echo "Fixing permissions and clearing cache..."; \
   	sudo mkdir -p data/prestashop/var/cache; \
    sudo mkdir -p data/prestashop/var/logs; \
    sudo find data/prestashop/var/cache -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +; \
    sudo chown -R 33:33 data/prestashop/var; \
    sudo chmod -R u+rwX data/prestashop/var; \
    sudo chown -R 33:33 data/prestashop/themes \
    sudo chmod -R u+rwX data/prestashop/themes \
    sudo chown 33:33 data/prestashop/.htaccess \
    sudo chmod 644 data/prestashop/.htaccess


	echo "Starting shop..."; \
	$(COMPOSE) up -d shop; \
	echo "Restore successful."

clean:
	$(COMPOSE) down --remove-orphans

fclean:
	$(COMPOSE) down --remove-orphans
	sudo rm -rf data/mysql/*
	sudo rm -rf data/prestashop/*

re: fclean all

.PHONY: all up down start stop restart logs ps clean fclean re backup restore